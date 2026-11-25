#!/opt/homebrew/bin/python3
"""songlinks — collect share links for a song across streaming services.

The Odesli/song.link public API was retired (401 PUBLIC_API_ACCESS_DEPRECATED,
July 2026), but song.link *pages* still work. Their matching is one-directional
(an Apple-keyed page lacks Spotify, a Spotify-keyed page lacks Apple, neither has
YouTube), so we merge several keyless sources:

  iTunes Search      -> Apple Music track id (+ song.link/i/<id> page)
  Deezer API         -> Deezer link + ISRC
  MusicBrainz (ISRC) -> Spotify (and sometimes others)
  song.link pages    -> Tidal, Amazon, Pandora, ... (parsed from __NEXT_DATA__)
  YouTube (yt-dlp)   -> YouTube + YouTube Music

Usage:
  songlinks "Artist" "Song"            # share text, copied to clipboard
  songlinks "Artist" "Song" --json
"""
from __future__ import annotations

import argparse
import json
import re
import subprocess
import sys
import time
import unicodedata
import os
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

UA_BROWSER = {"User-Agent": "Mozilla/5.0 (Macintosh) songlinks"}
# MusicBrainz asks for a contact URL or email in the User-Agent.
UA_MB = {"User-Agent": "songlinks/1.0 ( https://github.com/mintshows/SocialSongClips )",
         "Accept": "application/json"}

# display order + labels for the share text
PLATFORMS = [
    ("spotify", "Spotify"),
    ("appleMusic", "Apple Music"),
    ("youtubeMusic", "YouTube Music"),
    ("youtube", "YouTube"),
    ("tidal", "Tidal"),
    ("amazonMusic", "Amazon Music"),
    ("deezer", "Deezer"),
    ("pandora", "Pandora"),
    ("soundcloud", "SoundCloud"),
    ("bandcamp", "Bandcamp"),
]
MAIN = {"spotify", "appleMusic", "youtubeMusic", "youtube", "tidal", "amazonMusic", "deezer"}


def log(msg: str) -> None:
    print(msg, file=sys.stderr, flush=True)


def norm(s: str) -> str:
    s = unicodedata.normalize("NFKD", s or "").encode("ascii", "ignore").decode()
    return re.sub(r"[^a-z0-9 ]+", " ", s.lower()).split(" - ")[0].strip()


def get_json(url: str, headers=UA_BROWSER, timeout=15):
    with urllib.request.urlopen(urllib.request.Request(url, headers=headers), timeout=timeout) as r:
        return json.load(r)


def get_text(url: str, timeout=20) -> str:
    with urllib.request.urlopen(urllib.request.Request(url, headers=UA_BROWSER), timeout=timeout) as r:
        return r.read().decode("utf-8", "replace")


def clean_url(u: str) -> str:
    """Strip Odesli affiliate/tracking params, keep the ones that matter."""
    p = urllib.parse.urlsplit(u)
    q = urllib.parse.parse_qsl(p.query)
    keep = {"i", "trackAsin", "v"}
    q = [(k, v) for k, v in q if k in keep]
    host = p.netloc.replace("geo.music.apple.com", "music.apple.com")
    return urllib.parse.urlunsplit((p.scheme, host, p.path, urllib.parse.urlencode(q), ""))


# ------------------------------------------------------------------ sources
def itunes_lookup(artist: str, song: str, album: str | None = None) -> dict:
    from songclip import itunes_artwork  # shares album-aware ranking
    _, meta = itunes_artwork(artist, song, album)
    return meta


def _itunes_lookup_simple(artist: str, song: str) -> dict:
    q = urllib.parse.urlencode({"term": f"{artist} {song}", "entity": "song", "limit": 10})
    try:
        res = get_json(f"https://itunes.apple.com/search?{q}").get("results", [])
    except Exception as ex:  # noqa: BLE001
        log(f"  iTunes failed: {ex}"); return {}
    a, t = norm(artist), norm(song)
    good = [r for r in res if a in norm(r.get("artistName", "")) and
            (t in norm(r.get("trackName", "")) or norm(r.get("trackName", "")) in t)]
    good.sort(key=lambda r: (norm(r["trackName"]) == t, norm(r["artistName"]) == a), reverse=True)
    return good[0] if good else {}


def deezer_lookup(artist: str, song: str, secs: float = 0, album: str | None = None) -> dict:
    q = urllib.parse.urlencode({"q": f'artist:"{artist}" track:"{song}"'})
    try:
        data = get_json(f"https://api.deezer.com/search?{q}").get("data", [])
        if not data:
            data = get_json("https://api.deezer.com/search?" +
                            urllib.parse.urlencode({"q": f"{artist} {song}"})).get("data", [])
    except Exception as ex:  # noqa: BLE001
        log(f"  Deezer failed: {ex}"); return {}
    a, t = norm(artist), norm(song)
    cands = [d for d in data if a in norm(d["artist"]["name"]) and t in norm(d["title"])]
    from songclip import album_match
    cands.sort(key=lambda d: (not album_match(album, (d.get("album") or {}).get("title")),
                              abs(d.get("duration", 0) - secs) if secs else 0))
    if not cands:
        return {}
    try:
        return get_json(f"https://api.deezer.com/track/{cands[0]['id']}")  # has isrc
    except Exception:  # noqa: BLE001
        return cands[0]


def musicbrainz_isrc(isrc: str) -> dict[str, str]:
    out: dict[str, str] = {}
    d = {}
    for attempt in range(4):  # MB answers 503 when rate-limited
        try:
            d = get_json(f"https://musicbrainz.org/ws/2/isrc/{isrc}?inc=url-rels&fmt=json", UA_MB)
            break
        except urllib.error.HTTPError as ex:
            if ex.code == 404: return out
            time.sleep(1.5 * (attempt + 1))
        except Exception as ex:  # noqa: BLE001
            log(f"  MusicBrainz failed: {ex}"); return out
    else:
        log("  MusicBrainz unavailable (rate limited)"); return out
    for rec in d.get("recordings", []):
        for rel in rec.get("relations", []):
            u = (rel.get("url") or {}).get("resource", "")
            if "open.spotify.com/track/" in u: out.setdefault("spotify", u)
            elif "tidal.com" in u and "/track/" in u: out.setdefault("tidal", u)
            elif "soundcloud.com/" in u: out.setdefault("soundcloud", u)
            elif "bandcamp.com/track/" in u: out.setdefault("bandcamp", u)
            elif "music.apple.com" in u: out.setdefault("appleMusic", u)
    return out


def load_env() -> None:
    env = Path(__file__).resolve().parent / ".env"
    if env.exists():
        for line in env.read_text().splitlines():
            if "=" in line and not line.lstrip().startswith("#"):
                k, v = line.split("=", 1)
                os.environ.setdefault(k.strip(), v.strip().strip('"'))


def spotify_api(isrc: str | None, artist: str, song: str) -> str | None:
    """Optional: exact Spotify match via Web API if SPOTIFY_CLIENT_ID/SECRET are set."""
    load_env()
    cid, sec = os.environ.get("SPOTIFY_CLIENT_ID"), os.environ.get("SPOTIFY_CLIENT_SECRET")
    if not (cid and sec):
        return None
    import base64
    try:
        req = urllib.request.Request(
            "https://accounts.spotify.com/api/token", data=b"grant_type=client_credentials",
            headers={"Authorization": "Basic " + base64.b64encode(f"{cid}:{sec}".encode()).decode(),
                     "Content-Type": "application/x-www-form-urlencoded"})
        with urllib.request.urlopen(req, timeout=15) as r:
            tok = json.load(r)["access_token"]
        hdr = {"Authorization": f"Bearer {tok}"}
        for q in ([f"isrc:{isrc}"] if isrc else []) + [f'track:"{song}" artist:"{artist}"']:
            url = "https://api.spotify.com/v1/search?" + urllib.parse.urlencode(
                {"q": q, "type": "track", "limit": 5, "market": "US"})
            items = get_json(url, hdr)["tracks"]["items"]
            if items:
                return items[0]["external_urls"]["spotify"]
    except Exception as ex:  # noqa: BLE001
        log(f"  Spotify API failed: {ex}")
    return None


def _match_key(s: str, drop_brackets: bool = False) -> str:
    """'Weird Fishes/ Arpeggi' -> 'weird fishes arpeggi'. With drop_brackets, '(Remastered)' goes too."""
    if drop_brackets:
        s = re.sub(r"\s*[(\[].*?[)\]]", "", s or "")
    s = unicodedata.normalize("NFKD", s or "").encode("ascii", "ignore").decode()
    return re.sub(r"\s+", " ", re.sub(r"[^a-z0-9 ]+", " ", s.lower())).strip()


def bandcamp_search(artist: str, song: str, album: str | None = None) -> str | None:
    """A Bandcamp track URL from the artist's own page, or None.

    Many Bandcamp uploads use the artist name for covers and bootlegs, so a result must match
    the artist and the exact title, and also come from the artist's subdomain
    (radiohead.bandcamp.com) or from the same album as iTunes. The search page needs
    JavaScript, so this uses the JSON endpoint of the search box."""
    body = json.dumps({"search_text": f"{artist} {song}", "search_filter": "t",
                       "full_page": False, "fan_id": None}).encode()
    req = urllib.request.Request(
        "https://bandcamp.com/api/bcsearch_public_api/1/autocomplete_elastic", data=body,
        headers={**UA_BROWSER, "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=15) as r:
            results = json.load(r).get("auto", {}).get("results", [])
    except Exception as ex:  # noqa: BLE001
        log(f"  Bandcamp search failed: {ex}"); return None
    want_artist = _match_key(artist)
    titles = {_match_key(song), _match_key(song, drop_brackets=True)}
    want_album = {_match_key(album or ""), _match_key(album or "", drop_brackets=True)} - {""}
    for item in results:
        url = (item.get("item_url_path") or "").split("?")[0]
        if not (item.get("type") == "t" and url and _match_key(item.get("band_name", "")) == want_artist
                and _match_key(item.get("name", "")) in titles):
            continue
        subdomain = urllib.parse.urlsplit(url).netloc.split(".")[0]
        if subdomain == want_artist.replace(" ", "") or _match_key(item.get("album_name") or "") in want_album:
            return url
    return None


def songlink_page(url: str) -> tuple[str | None, dict[str, str]]:
    """Fetch a song.link page; return (canonical pageUrl, {platform: url})."""
    try:
        h = get_text(url)
    except Exception as ex:  # noqa: BLE001
        log(f"  song.link page failed: {ex}"); return None, {}
    m = re.search(r'<script id="__NEXT_DATA__"[^>]*>(.*?)</script>', h, re.S)
    if not m:
        return None, {}
    pd = json.loads(m.group(1)).get("props", {}).get("pageProps", {}).get("pageData") or {}
    links = {}
    for sec in pd.get("sections", []):
        for l in sec.get("links") or []:
            if l.get("url"):
                links.setdefault(l["platform"], clean_url(l["url"]))
    return pd.get("pageUrl"), links


def youtube_search(artist: str, song: str, secs: float = 0) -> str | None:
    try:
        from songclip import search_youtube  # same dir; reuses the ranking logic
        res = search_youtube(artist, song, secs)
        return res[0]["_url"] if res else None
    except Exception as ex:  # noqa: BLE001
        log(f"  YouTube search failed: {ex}"); return None


# ------------------------------------------------------------------ main API
def get_links(artist: str, song: str, itunes: dict | None = None, album: str | None = None,
              youtube_url: str | None = None, search_youtube: bool = True) -> dict:
    log("🔗 gathering streaming links …")
    itunes = itunes if itunes is not None else itunes_lookup(artist, song, album)
    secs = (itunes.get("trackTimeMillis") or 0) / 1000
    links: dict[str, str] = {}
    pages: dict[str, str] = {}

    if itunes.get("trackId"):
        links["appleMusic"] = clean_url(itunes["trackViewUrl"])
        page, l = songlink_page(f"https://song.link/i/{itunes['trackId']}")
        if page: pages["apple"] = page
        for k, v in l.items(): links.setdefault(k, v)

    dz = deezer_lookup(artist, song, secs, album or itunes.get("collectionName"))
    if dz.get("link"):
        links.setdefault("deezer", dz["link"])
    isrc = dz.get("isrc")
    if isrc:
        time.sleep(1)  # MusicBrainz asks for <=1 req/s
        for k, v in musicbrainz_isrc(isrc).items():
            links.setdefault(k, v)

    if "spotify" not in links:
        sp = spotify_api(isrc, artist, song)
        if sp: links["spotify"] = sp
    if links.get("spotify"):
        sid = links["spotify"].rstrip("/").split("/")[-1].split("?")[0]
        links["spotify"] = f"https://open.spotify.com/track/{sid}"
        page, l = songlink_page(f"https://song.link/s/{sid}")
        if page: pages["spotify"] = page
        for k, v in l.items(): links.setdefault(k, v)

    if "bandcamp" not in links:
        bc = bandcamp_search(itunes.get("artistName", artist), itunes.get("trackName", song),
                             album or itunes.get("collectionName"))
        if bc: links["bandcamp"] = bc

    if not youtube_url and search_youtube:
        youtube_url = youtube_search(artist, song, secs)
    if youtube_url:
        vid = urllib.parse.parse_qs(urllib.parse.urlsplit(youtube_url).query).get("v", [None])[0] \
            or youtube_url.rstrip("/").split("/")[-1]
        links.setdefault("youtube", f"https://www.youtube.com/watch?v={vid}")
        links.setdefault("youtubeMusic", f"https://music.youtube.com/watch?v={vid}")

    # search-link fallbacks for main services we couldn't resolve
    q = urllib.parse.quote(f"{artist} {song}")
    fallbacks = {
        "spotify": f"https://open.spotify.com/search/{q}",
        "appleMusic": f"https://music.apple.com/us/search?term={q}",
        "youtubeMusic": f"https://music.youtube.com/search?q={q}",
    }
    searched = []
    for k, u in fallbacks.items():
        if k not in links:
            links[k] = u; searched.append(k)

    # best single landing page: Spotify-keyed covers the most services, else Apple
    songlink = pages.get("spotify") or pages.get("apple")
    ordered = {k: links[k] for k, _ in PLATFORMS if k in links}
    return {
        "artist": itunes.get("artistName", artist),
        "song": itunes.get("trackName", song),
        "album": itunes.get("collectionName"),
        "isrc": isrc,
        "songlink": songlink,
        "songlink_pages": pages,
        "links": ordered,
        "search_fallbacks": searched,
    }


SHARE = ["spotify", "appleMusic", "youtube"]  # what goes in the share text by default


def share_text(r: dict, main_only: bool = True) -> str:
    labels = dict(PLATFORMS)
    lines = [f"🎵 {r['artist']} — {r['song']}", ""]
    keys = SHARE if main_only else list(r["links"])
    if not main_only and r.get("songlink"):
        lines.insert(1, r["songlink"])
    for k in keys:
        u = r["links"].get(k)
        if not u:
            continue
        tag = " (search)" if k in r["search_fallbacks"] else ""
        lines.append(f"{labels.get(k, k)}{tag}: {u}")
    return "\n".join(lines)


def to_clipboard(text: str) -> None:
    subprocess.run(["pbcopy"], input=text, text=True)


def main() -> int:
    ap = argparse.ArgumentParser(description="Get share links for a song on all major services.")
    ap.add_argument("artist"); ap.add_argument("song")
    ap.add_argument("--album", help="prefer this album's version")
    ap.add_argument("--youtube-url", help="use this YouTube URL instead of searching")
    ap.add_argument("--no-youtube", action="store_true", help="skip YouTube search (faster)")
    ap.add_argument("--all", action="store_true", help="include minor services in share text")
    ap.add_argument("--json", action="store_true")
    ap.add_argument("--no-copy", action="store_true")
    a = ap.parse_args()
    r = get_links(a.artist, a.song, album=a.album, youtube_url=a.youtube_url, search_youtube=not a.no_youtube)
    text = share_text(r, main_only=not a.all)
    r["share_text"] = text
    if not a.no_copy:
        to_clipboard(text); log("📋 share text copied to clipboard")
    print(json.dumps(r, indent=2, ensure_ascii=False) if a.json else text)
    return 0


if __name__ == "__main__":
    sys.exit(main())
