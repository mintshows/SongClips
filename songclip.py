#!/opt/homebrew/bin/python3
"""songclip — find a song on YouTube, clip N seconds at a timestamp, and render
a vertical (or square) MP4 with album art for Instagram / TikTok.

Usage:
  songclip "Artist" "Song" 1:42
  songclip "Artist" "Song" 1:42 --duration 15 --square
  songclip https://youtu.be/XXXX 1:42                       # paste a URL (live versions etc.)
  songclip "Artist" "Song" https://youtu.be/XXXX 1:42       # URL + names for better matching
  songclip "Artist" "Song" 1:42 --dry-run                   # just show the match

Machine-readable modes (for the macOS app):
  songclip --search-songs "halcyon few paper lanterns"       # iTunes song matches as JSON
  songclip "Artist" "Song" --sources [--album A]             # ranked YouTube sources as JSON
  songclip ... --progress-json                               # progress as JSON lines on stderr
  songclip ... --audio-file song.m4a                         # cut from a local copy, no download

Deps: yt-dlp, ffmpeg (Homebrew), Pillow (python3).
"""
from __future__ import annotations

import argparse
import json
import re
import shutil
import subprocess
import sys
import tempfile
import unicodedata
import urllib.parse
import urllib.request
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont, ImageEnhance

HERE = Path(__file__).resolve().parent
DEFAULT_OUT = Path.home() / "Library/Mobile Documents/com~apple~CloudDocs/SocialSongClips"
FONT_FILE = "/System/Library/Fonts/Avenir Next.ttc"
UA = {"User-Agent": "Mozilla/5.0 songclip"}


# ---------------------------------------------------------------- helpers
PROGRESS_JSON = False   # --progress-json: every stderr line is one JSON object


def log(msg: str) -> None:
    if PROGRESS_JSON:
        print(json.dumps({"type": "log", "message": msg}), file=sys.stderr, flush=True)
    else:
        print(msg, file=sys.stderr, flush=True)


def progress(step: str, msg: str) -> None:
    """A named step the app can show: lookup, search, download, artwork, render, links, done."""
    if PROGRESS_JSON:
        print(json.dumps({"type": "progress", "step": step, "message": msg}), file=sys.stderr, flush=True)
    else:
        log(msg)


def run(cmd: list[str], **kw) -> subprocess.CompletedProcess:
    return subprocess.run(cmd, check=True, text=True, capture_output=True, **kw)


def parse_ts(s: str) -> float:
    """'1:42', '01:02:03', '102', '1m42s', '1:42.5' -> seconds."""
    s = s.strip().lower()
    m = re.fullmatch(r"(?:(\d+)h)?(?:(\d+)m)?(?:(\d+(?:\.\d+)?)s)?", s)
    if m and any(m.groups()):
        h, mi, se = m.groups()
        return int(h or 0) * 3600 + int(mi or 0) * 60 + float(se or 0)
    parts = [float(p) for p in s.split(":")]
    secs = 0.0
    for p in parts:
        secs = secs * 60 + p
    return secs


def fmt_ts(sec: float) -> str:
    sec = int(round(sec))
    return f"{sec // 60}:{sec % 60:02d}"


def norm(s: str) -> str:
    s = unicodedata.normalize("NFKD", s).encode("ascii", "ignore").decode()
    return re.sub(r"\s+", " ", re.sub(r"[^a-z0-9 ]+", " ", s.lower())).strip()


def safe_name(s: str) -> str:
    return re.sub(r"\s+", " ", re.sub(r'[\\/:*?"<>|]+', " ", s)).strip()


# ---------------------------------------------------------------- search
BAD_WORDS = ["live", "cover", "reaction", "remix", "karaoke", "instrumental",
             "lyrics video", "slowed", "sped up", "8d", "nightcore", "tutorial",
             "lesson", "piano version", "acoustic version", "full album", "1 hour",
             "basement", "session", "sessions", "kexp", "tiny desk", "concert",
             "performance", "festival", "bbc", "unplugged", "demo", "edit",
             "extended", "bass cover", "drum cover", "guitar cover", "legendado",
             "letra", "traducida", "sub espanol", "lyrics"]


def score(entry: dict, artist: str, song: str, album_secs: float = 0) -> float:
    title = norm(entry.get("title") or "")
    chan = norm(entry.get("channel") or entry.get("uploader") or "")
    a, t = norm(artist), norm(song)
    sc = 0.0
    if t and t in title:
        sc += 40
    if a and (a in title or a in chan):
        sc += 25
    if chan.endswith(" topic"):
        sc += 30           # YouTube Music auto-generated "Artist - Topic" = studio audio
    if a and chan.replace(" topic", "").replace("vevo", "").replace(" ", "") == a.replace(" ", ""):
        sc += 15
    if a and a in chan:
        sc += 10
    if "vevo" in chan:
        sc += 8
    if "official audio" in title:
        sc += 15
    elif re.search(r"\bofficial\b", title):   # not "unofficial"
        sc += 6
    for w in BAD_WORDS:
        if re.search(rf"\b{re.escape(w)}\b", title) and w not in t:
            sc -= 35
    if re.search(r"\b(19|20)\d\d\b", title) and not re.search(r"\b(19|20)\d\d\b", t):
        sc -= 10   # dated titles are usually live shows
    dur = entry.get("duration") or 0
    if dur and album_secs:
        diff = abs(dur - album_secs)
        # matching the album length means timestamps line up with the record
        sc += 35 if diff <= 3 else 15 if diff <= 8 else -20 if diff > 20 else 0
    if dur:
        if dur > 15 * 60:
            sc -= 60
        elif dur < 60:
            sc -= 40
    return sc


def search_youtube(artist: str, song: str, album_secs: float = 0, n: int = 8) -> list[dict]:
    seen, entries = set(), []
    for q in (f"ytsearch{n}:{artist} - {song}", f"ytsearch{n}:{artist} {song} official audio"):
        try:
            out = run(["yt-dlp", "--flat-playlist", "-J", "--no-warnings", q]).stdout
        except subprocess.CalledProcessError:
            continue
        for e in json.loads(out).get("entries") or []:
            if e and e.get("id") not in seen:
                seen.add(e["id"]); entries.append(e)
    for e in entries:
        e["_score"] = score(e, artist, song, album_secs)
        e["_url"] = e.get("url") or f"https://www.youtube.com/watch?v={e['id']}"
    return sorted(entries, key=lambda e: e["_score"], reverse=True)


LIVE_RE = re.compile(r"\b(live|session|sessions|kexp|tiny desk|concert|unplugged|bbc|"
                     r"performance|festival|basement|acoustic|in studio)\b", re.I)


def is_live_version(title: str) -> bool:
    return bool(LIVE_RE.search(title))


def badges(entry: dict, song: str, album_secs: float = 0) -> list[dict]:
    """Short labels that explain the ranking. kind: good | warn | plain."""
    title = norm(entry.get("title") or "")
    chan = norm(entry.get("channel") or entry.get("uploader") or "")
    t = norm(song)
    out: list[dict] = []
    if chan.endswith(" topic"):
        out.append({"label": "Topic: studio audio", "kind": "good"})
    if "official audio" in title:
        out.append({"label": "Official audio", "kind": "good"})
    elif re.search(r"\bofficial\b", title) or "vevo" in chan:
        out.append({"label": "Official", "kind": "plain"})
    if is_live_version(entry.get("title") or "") and "live" not in t:
        out.append({"label": "Live", "kind": "warn"})
    for w in ("cover", "remix", "karaoke", "instrumental", "slowed", "sped up", "nightcore", "lyrics"):
        if re.search(rf"\b{re.escape(w)}\b", title) and w not in t:
            out.append({"label": w.capitalize(), "kind": "warn"})
            break
    dur = entry.get("duration") or 0
    if dur and album_secs:
        diff = dur - album_secs
        if abs(diff) <= 3:
            out.append({"label": "Length matches album", "kind": "good"})
        elif abs(diff) > 8:
            out.append({"label": f"{abs(round(diff))} s {'longer' if diff > 0 else 'shorter'} than album",
                        "kind": "warn"})
    return out


def names_from_video(info: dict) -> tuple[str, str]:
    """Best guess at (artist, song) from YouTube metadata/title."""
    if info.get("artist") and info.get("track"):
        return info["artist"].split(",")[0].strip(), info["track"].strip()
    title = info.get("title") or ""
    title = re.sub(r"\s*[\(\[][^\)\]]*[\)\]]", "", title)          # (Live at ...), [HD]
    title = re.split(r"\s+[|｜]\s+|\s+//\s+", title)[0]               # "Song | KEXP"
    title = re.sub(r"\s+(live|feat\.?|ft\.?)\b.*$", "", title, flags=re.I)
    title = title.replace("\u201c", '"').replace("\u201d", '"').strip()
    chan = re.sub(r"\s*-\s*Topic$", "", info.get("channel") or info.get("uploader") or "")
    q = re.search(r'^(.*?)\s*"([^"]+)"', title)
    m = re.match(r"^(.+?)(?:\s+[-–—]|:)\s+(.+)$", title)
    if q:                                     # Artist "Song" ...
        artist, song = (q.group(1) or chan), q.group(2)
    elif m:                                   # Artist - Song / Artist: Song
        artist, song = m.group(1), m.group(2)
    else:
        artist, song = chan, title
    return artist.strip(' "\''), song.strip(' "\'')


def names_match(meta: dict, artist: str) -> bool:
    a, m = norm(artist), norm(meta.get("artistName", ""))
    return bool(a) and (a in m or m in a)


def video_info(url: str) -> dict:
    return json.loads(run(["yt-dlp", "-J", "--no-warnings", "--no-playlist", url]).stdout)


# ---------------------------------------------------------------- artwork
def album_match(want: str | None, got: str | None) -> bool:
    if not want:
        return False
    strip = lambda x: re.sub(r"^(a|an|the) ", "", re.sub(r"\s+", " ", norm(re.sub(r"[\(\[].*?[\)\]]", "", x or ""))))
    w, g = strip(want), strip(got)
    return bool(w) and (w in g or g in w)


def itunes_artwork(artist: str, song: str, album: str | None = None,
                   fetch: bool = True) -> tuple[bytes | None, dict]:
    terms = [f"{artist} {song}"] + ([f"{artist} {album}", f"{song} {album}"] if album else [])
    results = []
    for term in terms:
        q = urllib.parse.urlencode({"term": term, "entity": "song", "limit": 50})
        try:
            with urllib.request.urlopen(urllib.request.Request(
                    f"https://itunes.apple.com/search?{q}", headers=UA), timeout=15) as r:
                results += json.load(r).get("results", [])
        except Exception as ex:  # noqa: BLE001
            log(f"  iTunes lookup failed: {ex}")
        if not album or any(album_match(album, r.get("collectionName")) and
                            norm(song) in norm(r.get("trackName", "")) for r in results):
            break
    a, t = norm(artist), norm(song)

    def rank(r):
        s = 0
        if norm(r.get("artistName", "")) == a: s += 2
        elif a in norm(r.get("artistName", "")): s += 1
        if norm(r.get("trackName", "")) == t: s += 2
        elif t in norm(r.get("trackName", "")): s += 1
        if album_match(album, r.get("collectionName")): s += 5
        return s

    results = [r for r in results if rank(r) >= 2 and t in norm(r.get("trackName", ""))]
    if not results:
        return None, {}
    best = max(results, key=rank)
    if album and not album_match(album, best.get("collectionName")):
        log(f"  ⚠ album '{album}' not found on iTunes; using '{best.get('collectionName')}'")
    url = best["artworkUrl100"].replace("100x100bb", "1400x1400bb")
    if not fetch:
        return None, best
    try:
        with urllib.request.urlopen(urllib.request.Request(url, headers=UA), timeout=15) as r:
            return r.read(), best
    except Exception as ex:  # noqa: BLE001
        log(f"  artwork download failed: {ex}")
        return None, best


def itunes_search(term: str, limit: int = 10) -> list[dict]:
    """Free-text song search on iTunes. One entry per artist/title/album."""
    q = urllib.parse.urlencode({"term": term, "entity": "song", "limit": min(200, limit * 4)})
    with urllib.request.urlopen(urllib.request.Request(
            f"https://itunes.apple.com/search?{q}", headers=UA), timeout=15) as r:
        results = json.load(r).get("results", [])
    seen, out = set(), []
    for r in results:
        k = (norm(r.get("artistName", "")), norm(r.get("trackName", "")), norm(r.get("collectionName", "")))
        if k in seen:
            continue
        seen.add(k)
        art = r.get("artworkUrl100") or ""
        out.append({"artist": r.get("artistName"), "song": r.get("trackName"),
                    "album": r.get("collectionName"), "year": (r.get("releaseDate") or "")[:4],
                    "seconds": (r.get("trackTimeMillis") or 0) / 1000,
                    "artwork": art.replace("100x100bb", "600x600bb"),
                    "trackId": r.get("trackId"), "url": r.get("trackViewUrl")})
        if len(out) >= limit:
            break
    return out


def youtube_thumb(info: dict) -> bytes | None:
    thumbs = sorted(info.get("thumbnails") or [], key=lambda t: (t.get("width") or 0) * (t.get("height") or 0))
    for t in reversed(thumbs):
        try:
            with urllib.request.urlopen(urllib.request.Request(t["url"], headers=UA), timeout=15) as r:
                return r.read()
        except Exception:  # noqa: BLE001
            continue
    return None


def load_font(size: int, want: str):
    for i in range(16):
        try:
            f = ImageFont.truetype(FONT_FILE, size, index=i)
        except OSError:
            break
        if f.getname()[1].lower() == want.lower():
            return f
    return ImageFont.truetype("/System/Library/Fonts/Helvetica.ttc", size)


def fit_text(draw, text, want, max_w, start, min_size=28):
    size = start
    while size > min_size:
        f = load_font(size, want)
        if draw.textlength(text, font=f) <= max_w:
            return f, text
        size -= 2
    f = load_font(min_size, want)
    while text and draw.textlength(text + "…", font=f) > max_w:
        text = text[:-1]
    return f, text.rstrip() + "…"


def save_cover(art_bytes: bytes, out: Path, max_px: int = 1400) -> None:
    """Save album art as a good-quality square JPEG next to the clip."""
    from io import BytesIO
    img = Image.open(BytesIO(art_bytes)).convert("RGB")
    w, h = img.size
    if w != h:
        sq = min(w, h)
        img = img.crop(((w - sq) // 2, (h - sq) // 2, (w + sq) // 2, (h + sq) // 2))
    if img.width > max_px:
        img = img.resize((max_px, max_px), Image.LANCZOS)
    img.save(out, "JPEG", quality=92, optimize=True, progressive=True)


def render_frame(art_bytes: bytes, artist: str, song: str, out: Path, square: bool) -> None:
    from io import BytesIO
    W, H = (1080, 1080) if square else (1080, 1920)
    art = Image.open(BytesIO(art_bytes)).convert("RGB")
    # crop non-square thumbnails (YouTube 16:9) to centered square
    w, h = art.size
    if w != h:
        s = min(w, h)
        art = art.crop(((w - s) // 2, (h - s) // 2, (w + s) // 2, (h + s) // 2))

    # background: art scaled to cover, heavy blur, darkened
    bg = art.resize((max(W, H), max(W, H)), Image.LANCZOS)
    bg = bg.crop(((bg.width - W) // 2, (bg.height - H) // 2, (bg.width + W) // 2, (bg.height + H) // 2))
    bg = bg.filter(ImageFilter.GaussianBlur(60))
    bg = ImageEnhance.Brightness(bg).enhance(0.55)

    art_size = 620 if square else 860
    fg = art.resize((art_size, art_size), Image.LANCZOS)
    # soft drop shadow
    shadow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    ax = (W - art_size) // 2
    ay = 110 if square else (H - art_size) // 2 - 140
    ImageDraw.Draw(shadow).rectangle((ax + 10, ay + 24, ax + art_size + 10, ay + art_size + 24), fill=(0, 0, 0, 170))
    shadow = shadow.filter(ImageFilter.GaussianBlur(30))
    frame = bg.convert("RGBA")
    frame.alpha_composite(shadow)
    frame.paste(fg, (ax, ay))

    d = ImageDraw.Draw(frame)
    max_w = W - 140
    f_song, song_t = fit_text(d, song, "Bold", max_w, 78 if not square else 60)
    f_art, art_t = fit_text(d, artist, "Medium", max_w, 54 if not square else 42)
    y = ay + art_size + (70 if not square else 50)
    d.text((W // 2, y), song_t, font=f_song, fill=(255, 255, 255), anchor="mt")
    y += f_song.size + 24
    d.text((W // 2, y), art_t, font=f_art, fill=(225, 225, 225, 220), anchor="mt")
    frame.convert("RGB").save(out, quality=95)


# ---------------------------------------------------------------- audio
def fetch_audio(url: str, start: float, dur: float, tmp: Path,
                fade_in: float = 0, fade_out: float = 0) -> Path:
    end = start + dur
    out_tmpl = str(tmp / "section.%(ext)s")
    progress("download", f"↓ downloading {fmt_ts(start)}–{fmt_ts(end)} …")
    try:
        run(["yt-dlp", "-f", "bestaudio/best", "--no-playlist", "--no-warnings",
             "--download-sections", f"*{start}-{end}", "-o", out_tmpl, url])
        files = list(tmp.glob("section.*"))
        if files and probe_duration(files[0]) >= dur - 1.5:
            return trim(files[0], 0, dur, tmp / "clip.m4a", fade_in, fade_out)
        log("  section download short/failed — falling back to full download")
    except subprocess.CalledProcessError as ex:
        log(f"  section download failed ({ex.stderr.strip().splitlines()[-1:]}) — full download")
    run(["yt-dlp", "-f", "bestaudio/best", "--no-playlist", "--no-warnings",
         "-o", str(tmp / "full.%(ext)s"), url])
    full = next(tmp.glob("full.*"))
    return trim(full, start, dur, tmp / "clip.m4a", fade_in, fade_out)


def probe_duration(p: Path) -> float:
    try:
        return float(run(["ffprobe", "-v", "error", "-show_entries", "format=duration",
                          "-of", "default=nw=1:nk=1", str(p)]).stdout.strip())
    except Exception:  # noqa: BLE001
        return 0.0


def trim(src: Path, start: float, dur: float, out: Path,
         fade_in: float = 0, fade_out: float = 0) -> Path:
    fades = []
    if fade_in > 0:
        fades.append(f"afade=t=in:st=0:d={fade_in}")
    if fade_out > 0:
        fades.append(f"afade=t=out:st={max(0.0, dur - fade_out)}:d={fade_out}")
    run(["ffmpeg", "-y", "-v", "error", "-ss", str(start), "-i", str(src), "-t", str(dur),
         "-vn", *(["-af", ",".join(fades)] if fades else []),
         "-c:a", "aac", "-b:a", "256k", "-ar", "44100", str(out)])
    return out


def make_video(frame: Path, audio: Path, out: Path) -> None:
    dur = probe_duration(audio)
    run(["ffmpeg", "-y", "-v", "error",
         "-loop", "1", "-framerate", "30", "-i", str(frame), "-i", str(audio),
         "-c:v", "libx264", "-tune", "stillimage", "-preset", "medium", "-crf", "18",
         "-pix_fmt", "yuv420p", "-r", "30",
         "-c:a", "aac", "-b:a", "256k", "-t", f"{dur:.3f}", "-movflags", "+faststart", str(out)])


# ---------------------------------------------------------------- mac niceties
def copy_file_to_clipboard(p: Path) -> None:
    script = f'set the clipboard to (POSIX file "{p}")'
    subprocess.run(["osascript", "-e", script], capture_output=True)


def reveal(p: Path) -> None:
    subprocess.run(["open", "-R", str(p)], capture_output=True)


# ---------------------------------------------------------------- main
def main() -> int:
    ap = argparse.ArgumentParser(description="Clip a song from YouTube into a social-ready MP4.")
    ap.add_argument("args", nargs="*", metavar="ARG",
                    help='"Artist" "Song" START  |  URL START  |  "Artist" "Song" URL START')
    ap.add_argument("-d", "--duration", type=parse_ts, default=30.0,
                    help="clip length: 30 (default), 60, 1m, 1:00 (max 5m)")
    ap.add_argument("--album", help="prefer this album's version (artwork, length, links)")
    ap.add_argument("--url", help="use this YouTube URL instead of searching")
    ap.add_argument("--art", help="cover image path, or 'youtube' to use the video thumbnail")
    ap.add_argument("--square", action="store_true", help="1080x1080 instead of 1080x1920")
    ap.add_argument("-o", "--outdir", default=str(DEFAULT_OUT))
    ap.add_argument("--dry-run", action="store_true", help="show the match and exit")
    ap.add_argument("--no-reveal", action="store_true", help="don't copy/reveal in Finder")
    ap.add_argument("--json", action="store_true", help="print result as JSON on stdout")
    ap.add_argument("--no-links", action="store_true", help="skip streaming-link lookup")
    ap.add_argument("--no-video", action="store_true",
                    help="save the cover and the audio clip (.m4a), but not the video (the app renders it)")
    ap.add_argument("--search-songs", metavar="TEXT", help="print iTunes song matches as JSON and exit")
    ap.add_argument("--sources", action="store_true",
                    help='with "Artist" "Song": print ranked YouTube sources as JSON and exit')
    ap.add_argument("--album-seconds", type=float, help="album track length (skips the iTunes lookup)")
    ap.add_argument("--audio-file", help="cut from this local audio file instead of downloading")
    ap.add_argument("--fade-in", type=float, default=0.0, help="audio fade-in seconds")
    ap.add_argument("--fade-out", type=float, default=0.0, help="audio fade-out seconds")
    ap.add_argument("--progress-json", action="store_true", help="stderr as JSON lines")
    a = ap.parse_args()
    global PROGRESS_JSON
    PROGRESS_JSON = a.progress_json

    if a.search_songs:
        print(json.dumps({"songs": itunes_search(a.search_songs)}, indent=2, ensure_ascii=False))
        return 0
    if a.sources:
        if len(a.args) != 2:
            ap.error('--sources needs "Artist" "Song"')
        artist, song = a.args
        secs = a.album_seconds
        if secs is None:
            _, meta = itunes_artwork(artist, song, a.album, fetch=False)
            secs = (meta.get("trackTimeMillis") or 0) / 1000
        progress("search", f"🔎 searching YouTube: {artist} - {song}")
        res = search_youtube(artist, song, secs)
        out = [{"id": e.get("id"), "url": e["_url"], "title": e.get("title"),
                "channel": e.get("channel") or e.get("uploader"), "duration": e.get("duration"),
                "score": e["_score"], "best": i == 0, "badges": badges(e, song, secs)}
               for i, e in enumerate(res)]
        print(json.dumps({"artist": artist, "song": song, "album_seconds": secs, "sources": out},
                         indent=2, ensure_ascii=False))
        return 0
    urls = [x for x in a.args if re.match(r"https?://", x)]
    rest = [x for x in a.args if not re.match(r"https?://", x)]
    if urls:
        a.url = urls[0]
    if not rest:
        ap.error("missing start timestamp")
    a.start, names = rest[-1], rest[:-1]
    if len(names) not in (0, 2) or (not names and not a.url):
        ap.error('use: "Artist" "Song" START  or  URL START')
    a.artist, a.song = (names + [None, None])[:2]

    for tool in ("yt-dlp", "ffmpeg", "ffprobe"):
        if not shutil.which(tool):
            log(f"missing dependency: {tool} (brew install {tool.replace('ffprobe', 'ffmpeg')})")
            return 2

    start = parse_ts(a.start)
    if not 1 <= a.duration <= 300:
        log("duration must be between 1s and 5m"); return 1
    alts: list[dict] = []
    info, live = None, False
    if a.url:
        info = video_info(a.url)
        live = is_live_version(info.get("title") or "")
        if not (a.artist and a.song):
            a.artist, a.song = names_from_video(info)
            log(f"🎵 from video: {a.artist} — {a.song}{'  (live)' if live else ''}")
    progress("lookup", "🍎 looking up album metadata/artwork on iTunes …")
    want_itunes_art = not a.art
    _, meta = itunes_artwork(a.artist, a.song, a.album)  # metadata always (links, album)
    itunes_art = _ if want_itunes_art else None
    album_secs = (meta.get("trackTimeMillis") or 0) / 1000
    if meta and a.url and not a.album and not names_match(meta, a.artist):
        meta, itunes_art = {}, None  # don't attach some other artist's art to a pasted video
    if meta:
        log(f"  {meta.get('artistName')} — {meta.get('trackName')} "
            f"({meta.get('collectionName')}, {fmt_ts(album_secs)})")
    if a.url:
        url = a.url
    else:
        progress("search", f"🔎 searching YouTube: {a.artist} - {a.song}")
        results = search_youtube(a.artist, a.song, album_secs)
        if not results:
            log("no results"); return 1
        pick, alts = results[0], results[1:4]
        url = pick["_url"]
    info = info or video_info(url)
    length = info.get("duration") or 0
    log(f"✓ match: {info.get('title')}  [{info.get('channel') or info.get('uploader')}]  "
        f"{fmt_ts(length)}  {info.get('webpage_url', url)}")
    for e in alts:
        log(f"    alt: {e.get('title')}  [{e.get('channel')}]  "
            f"{fmt_ts(e.get('duration') or 0)}  {e['_url']}")

    if length and start >= length:
        log(f"start {fmt_ts(start)} is past the end of the video ({fmt_ts(length)})"); return 1
    dur = min(a.duration, length - start) if length else a.duration

    result = {"match": {"title": info.get("title"), "channel": info.get("channel"),
                        "url": info.get("webpage_url", url), "duration": length},
              "alternates": [{"title": e.get("title"), "channel": e.get("channel"),
                              "url": e["_url"]} for e in alts],
              "start": fmt_ts(start), "clip_seconds": dur,
              "artist": a.artist, "song": a.song, "live": live}
    if a.dry_run:
        if a.json: print(json.dumps(result, indent=2))
        return 0

    outdir = Path(a.outdir).expanduser()
    if Path(a.outdir).expanduser() == DEFAULT_OUT:
        import datetime as _dt
        outdir = outdir / _dt.date.today().isoformat()   # iCloud/SocialSongClips/YYYY-MM-DD/
    outdir.mkdir(parents=True, exist_ok=True)
    stamp = fmt_ts(start).replace(":", "m") + "s"
    length_tag = ("" if round(dur) == 30 else f", {int(round(dur))}s") + (", live" if live else "")
    out = outdir / f"{safe_name(a.artist)} - {safe_name(a.song)} ({stamp}{length_tag}).mp4"

    with tempfile.TemporaryDirectory(prefix="songclip-") as td:
        tmp = Path(td)
        if a.audio_file:
            progress("download", "✂ cutting from the local audio file …")
            audio = trim(Path(a.audio_file).expanduser(), start, dur, tmp / "clip.m4a",
                         a.fade_in, a.fade_out)
        else:
            audio = fetch_audio(url, start, dur, tmp, a.fade_in, a.fade_out)

        progress("artwork", "🎨 artwork …")
        if a.art and a.art.lower() == "youtube":
            art, src = youtube_thumb(info), "YouTube thumbnail"
        elif a.art:
            art, src = Path(a.art).expanduser().read_bytes(), "file"
        else:
            art = itunes_art
            src = f"iTunes ({meta.get('collectionName')})" if art else ""
            if not art:
                art, src = youtube_thumb(info), "YouTube thumbnail"
        if not art:
            log("no artwork found"); return 1
        log(f"  using {src}")
        result["artwork"] = src
        save_cover(art, out.with_suffix(".jpg"))
        result["cover"] = str(out.with_suffix(".jpg"))
        if a.no_video:
            shutil.copyfile(audio, out.with_suffix(".m4a"))
            result["audio"] = str(out.with_suffix(".m4a"))
        else:
            frame = tmp / "frame.jpg"
            render_frame(art, a.artist, a.song, frame, a.square)
            progress("render", "🎬 rendering video …")
            make_video(frame, audio, out)

    result["output"] = str(out)
    if not a.no_links:
        try:
            import songlinks
            songlinks.log = log   # keep --progress-json output clean
            progress("links", "🔗 gathering streaming links …")
            lr = songlinks.get_links(a.artist, a.song, itunes=meta, album=a.album,
                                     youtube_url=info.get("webpage_url", url),
                                     search_youtube=False)
            text = songlinks.share_text(lr)
            out.with_suffix(".txt").write_text(text + "\n")
            result["links"] = lr
            result["share_text"] = text
            log("\n" + text + "\n")
        except Exception as ex:  # noqa: BLE001
            log(f"  link lookup failed: {ex}")
    made = Path(result.get("audio") or out)
    result["seconds"] = round(probe_duration(made), 2)
    progress("done", f"✅ {made}  ({result['seconds']}s, {made.stat().st_size / 1e6:.1f} MB)")
    if not a.no_reveal and not a.no_video:
        copy_file_to_clipboard(out); reveal(out)
        log("📋 copied to clipboard and revealed in Finder")
    if a.json:
        print(json.dumps(result, indent=2))
    else:
        print(out)
    return 0


if __name__ == "__main__":
    sys.exit(main())
