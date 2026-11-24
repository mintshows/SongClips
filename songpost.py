#!/opt/homebrew/bin/python3
"""songpost — post a songclip as a 2-post thread to Mastodon and Bluesky.

  Post 1: your caption + the MP4 clip
  Post 2 (reply): song title + streaming links (from the clip's .txt) + album art (.jpg)

Usage:
  songpost "<clip>.mp4" --text "caption"             # preview, then ask y/N (TTY only)
  songpost "<clip>.mp4" --text "caption" --yes       # post without prompting
  songpost "<clip>.mp4" --text "..." --only bluesky  # one platform
  songpost "<clip>.mp4" --delete                     # undo: delete posts recorded in the log
  songpost --check                                   # verify credentials

Credentials (never paste them into chat) — in .env next to this script
(chmod 600) or the macOS Keychain (service "songpost", account = key name):
  MASTODON_URL=https://your.instance
  MASTODON_TOKEN=...             # Preferences > Development > New app (write:statuses, write:media, read:accounts)
  BLUESKY_HANDLE=you.bsky.social
  BLUESKY_APP_PASSWORD=...       # Settings > Privacy and security > App passwords

A log of what was posted is written next to the clip as "<clip>.posted.json".
Re-running skips platforms already done (or finishes a half-done thread).
"""
from __future__ import annotations

import argparse
import datetime as dt
import json
import os
import re
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid
from pathlib import Path

HERE = Path(__file__).resolve().parent
PLATFORMS = ["mastodon", "bluesky"]
UA = "songpost/1.0 (+https://github.com/mintshows/SocialSongClips)"
BSKY_LIMIT = 300
MASTO_LIMIT = 500
SHARE_ORDER = ["Spotify", "Apple Music", "YouTube"]


# ------------------------------------------------------------------ utils
def log(msg: str) -> None:
    print(msg, file=sys.stderr, flush=True)


def cred(key: str) -> str | None:
    if os.environ.get(key):
        return os.environ[key]
    env = HERE / ".env"
    if env.exists():
        for line in env.read_text().splitlines():
            if "=" in line and not line.lstrip().startswith("#"):
                k, v = line.split("=", 1)
                if k.strip() == key and v.strip():
                    return v.strip().strip('"').strip("'")
    r = subprocess.run(["security", "find-generic-password", "-s", "songpost", "-a", key, "-w"],
                       capture_output=True, text=True)
    return r.stdout.strip() or None


class HTTPFail(RuntimeError):
    def __init__(self, status: int, body: str, url: str):
        super().__init__(f"HTTP {status} from {url.split('?')[0]}: {body[:400]}")
        self.status, self.body = status, body


def http(method: str, url: str, headers: dict | None = None, data: bytes | None = None,
         json_body=None, timeout: int = 300):
    h = {"User-Agent": UA, **(headers or {})}
    if json_body is not None:
        data = json.dumps(json_body).encode()
        h["Content-Type"] = "application/json"
    req = urllib.request.Request(url, data=data, headers=h, method=method)
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            raw = r.read()
            status = r.status
    except urllib.error.HTTPError as ex:
        raise HTTPFail(ex.code, ex.read().decode("utf-8", "replace"), url) from None
    try:
        return status, json.loads(raw) if raw else {}
    except ValueError:
        return status, {"_raw": raw.decode("utf-8", "replace")}


def multipart(fields: dict[str, str], files: dict[str, tuple[str, bytes, str]]):
    b = uuid.uuid4().hex
    out = bytearray()
    for k, v in fields.items():
        out += f'--{b}\r\nContent-Disposition: form-data; name="{k}"\r\n\r\n{v}\r\n'.encode()
    for k, (fname, content, ctype) in files.items():
        out += (f'--{b}\r\nContent-Disposition: form-data; name="{k}"; filename="{fname}"\r\n'
                f"Content-Type: {ctype}\r\n\r\n").encode() + content + b"\r\n"
    out += f"--{b}--\r\n".encode()
    return bytes(out), f"multipart/form-data; boundary={b}"


def dims(path: Path) -> tuple[int, int]:
    r = subprocess.run(["ffprobe", "-v", "error", "-select_streams", "v:0", "-show_entries",
                        "stream=width,height", "-of", "csv=p=0", str(path)],
                       capture_output=True, text=True)
    try:
        w, h = r.stdout.strip().split(",")[:2]
        return int(w), int(h)
    except ValueError:
        return 1080, 1080


def clean_title(s: str) -> str:
    """'Slide Away (2016 Remastered)' -> 'Slide Away'."""
    s = re.sub(r"\s*[\(\[][^\)\]]*remaster[^\)\]]*[\)\]]", "", s, flags=re.I)
    s = re.sub(r"\s+-\s+(\d{4}\s+)?remaster(ed)?(\s+\d{4})?(\s+version)?$", "", s, flags=re.I)
    return s.strip()


# ------------------------------------------------------------------ clip bundle
def load_bundle(mp4: Path) -> dict:
    txt, jpg = mp4.with_suffix(".txt"), mp4.with_suffix(".jpg")
    if not mp4.exists():
        sys.exit(f"clip not found: {mp4}")
    if not txt.exists():
        sys.exit(f"missing links file: {txt} (run songclip first)")
    lines = [l.strip() for l in txt.read_text().splitlines()]
    title_line = next((l for l in lines if l), "")
    title = re.sub(r"^🎵\s*", "", title_line)
    artist, _, song = title.partition(" — ")
    links: dict[str, str] = {}
    for l in lines:
        m = re.match(r"^(.+?):\s+(https?://\S+)$", l)
        if m:
            links[m.group(1).strip()] = m.group(2)
    return {"mp4": mp4, "jpg": jpg if jpg.exists() else None, "txt": txt,
            "artist": artist.strip(), "song": clean_title(song.strip()) or title,
            "links": links}


def reply_text_plain(b: dict) -> str:
    """Mastodon reply: title + 'Label: url' lines (URLs count as 23 chars there)."""
    lines = [f"🎵 {b['artist']} — {b['song']}", ""]
    lines += [f"{k}: {v}" for k, v in ordered_links(b)]
    return "\n".join(lines)


def ordered_links(b: dict) -> list[tuple[str, str]]:
    def key(item):
        base = item[0].replace(" (search)", "")
        return SHARE_ORDER.index(base) if base in SHARE_ORDER else 99
    return sorted(b["links"].items(), key=key)


def masto_len(text: str) -> int:
    return len(re.sub(r"https?://\S+", "x" * 23, text))


# ------------------------------------------------------------------ bluesky rich text
URL_RE = re.compile(r"https?://[^\s<>\"]+[^\s<>\".,;:!?)\]]")
TAG_RE = re.compile(r"(?:(?<=\s)|^)#([^\s#.,;:!?()\[\]]+)")


def bpos(text: str, i: int) -> int:
    return len(text[:i].encode("utf-8"))


def auto_facets(text: str) -> list[dict]:
    facets = []
    for m in URL_RE.finditer(text):
        facets.append({"index": {"byteStart": bpos(text, m.start()), "byteEnd": bpos(text, m.end())},
                       "features": [{"$type": "app.bsky.richtext.facet#link", "uri": m.group(0)}]})
    for m in TAG_RE.finditer(text):
        facets.append({"index": {"byteStart": bpos(text, m.start()), "byteEnd": bpos(text, m.end())},
                       "features": [{"$type": "app.bsky.richtext.facet#tag", "tag": m.group(1)}]})
    return facets


def rich(segments: list[tuple[str, str | None]]) -> tuple[str, list[dict]]:
    """[(text, link-or-None), ...] -> (text, facets) with link labels clickable."""
    text, facets = "", []
    for s, link in segments:
        start = len(text.encode("utf-8"))
        text += s
        if link:
            facets.append({"index": {"byteStart": start, "byteEnd": len(text.encode("utf-8"))},
                           "features": [{"$type": "app.bsky.richtext.facet#link", "uri": link}]})
    return text, facets


def bsky_reply_rich(b: dict) -> tuple[str, list[dict]]:
    segs: list[tuple[str, str | None]] = [(f"🎵 {b['artist']} — {b['song']}\n\nListen: ", None)]
    for i, (label, url) in enumerate(ordered_links(b)):
        if i:
            segs.append((" · ", None))
        segs.append((label, url))
    return rich(segs)


# ------------------------------------------------------------------ Mastodon
class Mastodon:
    name = "mastodon"

    def __init__(self):
        self.base = (cred("MASTODON_URL") or "").rstrip("/")
        self.token = cred("MASTODON_TOKEN")
        if not (self.base and self.token):
            raise RuntimeError("MASTODON_URL / MASTODON_TOKEN not configured")
        if not self.base.startswith("http"):
            self.base = "https://" + self.base
        self.h = {"Authorization": f"Bearer {self.token}"}

    def whoami(self) -> str:
        _, me = http("GET", f"{self.base}/api/v1/accounts/verify_credentials", self.h)
        return f"@{me['acct']}@{urllib.parse.urlsplit(self.base).hostname}"

    def upload(self, path: Path, ctype: str, alt: str) -> str:
        body, ct = multipart({"description": alt}, {"file": (path.name, path.read_bytes(), ctype)})
        status, m = http("POST", f"{self.base}/api/v2/media", {**self.h, "Content-Type": ct}, body)
        mid = m["id"]
        deadline = time.time() + 600
        while status == 202 or not m.get("url"):
            if time.time() > deadline:
                raise RuntimeError("Mastodon media processing timed out")
            time.sleep(3)
            try:
                status, m = http("GET", f"{self.base}/api/v1/media/{mid}", self.h)
            except HTTPFail as ex:
                if ex.status != 206:
                    raise
                status = 202
        return mid

    def post(self, text: str, media_id: str, reply_to: str | None, visibility: str) -> dict:
        body = {"status": text, "media_ids": [media_id], "visibility": visibility, "language": "en"}
        if reply_to:
            body["in_reply_to_id"] = reply_to
        _, s = http("POST", f"{self.base}/api/v1/statuses",
                    {**self.h, "Idempotency-Key": str(uuid.uuid4())}, json_body=body)
        return {"id": s["id"], "url": s.get("url")}

    def delete(self, p: dict) -> None:
        http("DELETE", f"{self.base}/api/v1/statuses/{p['id']}", self.h)


# ------------------------------------------------------------------ Bluesky
class Bluesky:
    name = "bluesky"

    def __init__(self):
        self.ident = cred("BLUESKY_HANDLE")
        pw = cred("BLUESKY_APP_PASSWORD")
        if not (self.ident and pw):
            raise RuntimeError("BLUESKY_HANDLE / BLUESKY_APP_PASSWORD not configured")
        self.ident = self.ident.strip().lstrip("@")
        if "." not in self.ident and not self.ident.startswith("did:"):
            self.ident += ".bsky.social"   # bare 'yourname' -> 'yourname.bsky.social'
        entry = cred("BLUESKY_SERVICE") or "https://bsky.social"
        _, s = http("POST", f"{entry}/xrpc/com.atproto.server.createSession",
                    json_body={"identifier": self.ident.lstrip("@"), "password": pw})
        self.did, self.handle, self.jwt = s["did"], s["handle"], s["accessJwt"]
        self.pds = entry
        for svc in (s.get("didDoc") or {}).get("service", []):
            if svc.get("id") == "#atproto_pds":
                self.pds = svc["serviceEndpoint"].rstrip("/")
        self.h = {"Authorization": f"Bearer {self.jwt}"}

    def whoami(self) -> str:
        return f"@{self.handle}"

    def upload_blob(self, data: bytes, ctype: str) -> dict:
        _, r = http("POST", f"{self.pds}/xrpc/com.atproto.repo.uploadBlob",
                    {**self.h, "Content-Type": ctype}, data)
        return r["blob"]

    def upload_image(self, path: Path) -> dict:
        data = path.read_bytes()
        if len(data) > 950_000:  # Bluesky image blob limit ~976KB
            with tempfile.TemporaryDirectory() as td:
                out = Path(td) / "small.jpg"
                for px, q in ((1400, 85), (1200, 80), (1000, 75), (800, 70)):
                    subprocess.run(["sips", "-Z", str(px), "-s", "format", "jpeg",
                                    "-s", "formatOptions", str(q), str(path), "--out", str(out)],
                                   capture_output=True)
                    data = out.read_bytes()
                    if len(data) <= 950_000:
                        break
        return self.upload_blob(data, "image/jpeg")

    def upload_video(self, path: Path) -> dict:
        """Preferred: Bluesky video service (transcodes for playback). Fallback: raw blob."""
        try:
            aud = "did:web:" + urllib.parse.urlsplit(self.pds).hostname
            q = urllib.parse.urlencode({"aud": aud, "lxm": "com.atproto.repo.uploadBlob",
                                        "exp": int(time.time()) + 1800})
            _, t = http("GET", f"{self.pds}/xrpc/com.atproto.server.getServiceAuth?{q}", self.h)
            vh = {"Authorization": f"Bearer {t['token']}"}
            q = urllib.parse.urlencode({"did": self.did, "name": f"{uuid.uuid4().hex}.mp4"})
            try:
                _, job = http("POST", f"https://video.bsky.app/xrpc/app.bsky.video.uploadVideo?{q}",
                              {**vh, "Content-Type": "video/mp4"}, path.read_bytes())
            except HTTPFail as ex:
                if ex.status == 409 and "jobId" in ex.body:   # already uploaded
                    job = json.loads(ex.body)
                else:
                    raise
            job = job.get("jobStatus", job)
            job_id = job["jobId"]
            deadline = time.time() + 600
            while True:
                if job.get("blob"):
                    return job["blob"]
                if job.get("state") == "JOB_STATE_FAILED":
                    raise RuntimeError(f"video processing failed: {job.get('error') or job.get('message')}")
                if time.time() > deadline:
                    raise RuntimeError("video processing timed out")
                time.sleep(3)
                _, j = http("GET", "https://video.bsky.app/xrpc/app.bsky.video.getJobStatus?" +
                            urllib.parse.urlencode({"jobId": job_id}), vh)
                job = j.get("jobStatus", j)
        except Exception as ex:  # noqa: BLE001
            log(f"  bluesky video service failed ({ex}); falling back to direct blob upload")
            return self.upload_blob(path.read_bytes(), "video/mp4")

    def create(self, record: dict) -> dict:
        _, r = http("POST", f"{self.pds}/xrpc/com.atproto.repo.createRecord", self.h,
                    json_body={"repo": self.did, "collection": "app.bsky.feed.post", "record": record})
        rkey = r["uri"].rsplit("/", 1)[-1]
        return {"uri": r["uri"], "cid": r["cid"],
                "url": f"https://bsky.app/profile/{self.handle}/post/{rkey}"}

    def delete(self, p: dict) -> None:
        rkey = p["uri"].rsplit("/", 1)[-1]
        http("POST", f"{self.pds}/xrpc/com.atproto.repo.deleteRecord", self.h,
             json_body={"repo": self.did, "collection": "app.bsky.feed.post", "rkey": rkey})


# ------------------------------------------------------------------ flows
def now_iso() -> str:
    return dt.datetime.now(dt.timezone.utc).isoformat().replace("+00:00", "Z")


def alt_texts(b: dict) -> tuple[str, str]:
    return (f"Audio clip of \"{b['song']}\" by {b['artist']}, shown over the album art.",
            f"Album art for \"{b['song']}\" by {b['artist']}.")


def post_mastodon(b: dict, caption: str, done: list, save, visibility: str) -> list:
    m = Mastodon()
    alt_v, alt_i = alt_texts(b)
    if not done:
        log("  mastodon: uploading video …")
        mid = m.upload(b["mp4"], "video/mp4", alt_v)
        done.append(m.post(caption, mid, None, visibility)); save()
        log(f"  mastodon: post 1 → {done[0]['url']}")
    if len(done) == 1:
        if not b["jpg"]:
            raise RuntimeError("no album art .jpg next to the clip")
        mid = m.upload(b["jpg"], "image/jpeg", alt_i)
        done.append(m.post(reply_text_plain(b), mid, done[0]["id"],
                           "unlisted" if visibility == "public" else visibility)); save()
        log(f"  mastodon: post 2 → {done[1]['url']}")
    return done


def post_bluesky(b: dict, caption: str, done: list, save) -> list:
    bs = Bluesky()
    alt_v, alt_i = alt_texts(b)
    if not done:
        log("  bluesky: uploading video …")
        blob = bs.upload_video(b["mp4"])
        w, h = dims(b["mp4"])
        rec = {"$type": "app.bsky.feed.post", "text": caption, "createdAt": now_iso(), "langs": ["en"],
               "embed": {"$type": "app.bsky.embed.video", "video": blob, "alt": alt_v,
                         "aspectRatio": {"width": w, "height": h}}}
        f = auto_facets(caption)
        if f: rec["facets"] = f
        done.append(bs.create(rec)); save()
        log(f"  bluesky: post 1 → {done[0]['url']}")
    if len(done) == 1:
        if not b["jpg"]:
            raise RuntimeError("no album art .jpg next to the clip")
        blob = bs.upload_image(b["jpg"])
        w, h = dims(b["jpg"])
        text, facets = bsky_reply_rich(b)
        root = {"uri": done[0]["uri"], "cid": done[0]["cid"]}
        rec = {"$type": "app.bsky.feed.post", "text": text, "facets": facets, "createdAt": now_iso(),
               "langs": ["en"], "reply": {"root": root, "parent": root},
               "embed": {"$type": "app.bsky.embed.images",
                         "images": [{"image": blob, "alt": alt_i, "aspectRatio": {"width": w, "height": h}}]}}
        done.append(bs.create(rec)); save()
        log(f"  bluesky: post 2 → {done[1]['url']}")
    return done


def preview(b: dict, caption: str, plats: list[str], state: dict) -> list[str]:
    problems = []
    print(f"Clip:  {b['mp4'].name}\nArt:   {b['jpg'].name if b['jpg'] else '— MISSING —'}\n")
    for p in plats:
        status = "already posted — will skip" if len(state.get(p, {}).get("posts", [])) >= 2 else \
                 "half done — will post reply only" if state.get(p, {}).get("posts") else ""
        print(f"━━ {p.upper()} {('(' + status + ')') if status else ''}")
        if p == "mastodon":
            r = reply_text_plain(b)
            print(f"[1] {caption}\n    📎 video  ({masto_len(caption)}/{MASTO_LIMIT})")
            print("[2] ↳ " + r.replace("\n", "\n      ") + f"\n    📎 album art  ({masto_len(r)}/{MASTO_LIMIT})")
            if masto_len(caption) > MASTO_LIMIT: problems.append("mastodon caption too long")
        if p == "bluesky":
            t, _ = bsky_reply_rich(b)
            print(f"[1] {caption}\n    📎 video  ({len(caption)}/{BSKY_LIMIT})")
            print("[2] ↳ " + t.replace("\n", "\n      ") + f"\n    📎 album art  ({len(t)}/{BSKY_LIMIT})"
                  "\n    (link labels are clickable)")
            if len(caption) > BSKY_LIMIT: problems.append(f"bluesky caption too long ({len(caption)}/{BSKY_LIMIT})")
            if len(t) > BSKY_LIMIT: problems.append("bluesky reply too long")
        print()
    if not b["links"]:
        problems.append("no links found in .txt")
    return problems


def main() -> int:
    ap = argparse.ArgumentParser(description="Post a songclip thread to Mastodon + Bluesky.")
    ap.add_argument("clip", nargs="?", help="path to the .mp4 from songclip")
    ap.add_argument("-t", "--text", help="caption for post 1")
    ap.add_argument("--only", help="comma list: mastodon,bluesky")
    ap.add_argument("--yes", action="store_true", help="post without the y/N prompt")
    ap.add_argument("--dry-run", action="store_true", help="preview only")
    ap.add_argument("--force", action="store_true", help="re-post even if the log says done")
    ap.add_argument("--delete", action="store_true", help="delete the posts recorded in the log")
    ap.add_argument("--mastodon-visibility", default="public",
                    choices=["public", "unlisted", "private", "direct"],
                    help="post 1 visibility (reply goes unlisted when public). 'direct' = test post only you see")
    ap.add_argument("--check", action="store_true", help="verify credentials and exit")
    ap.add_argument("--json", action="store_true")
    a = ap.parse_args()

    plats = [p.strip() for p in (a.only or ",".join(PLATFORMS)).split(",") if p.strip()]
    if bad := [p for p in plats if p not in PLATFORMS]:
        sys.exit(f"unknown platform(s): {bad}")
    clients = {"mastodon": Mastodon, "bluesky": Bluesky}

    if a.check:
        ok = True
        for p in plats:
            try:
                print(f"✓ {p}: {clients[p]().whoami()}")
            except Exception as ex:  # noqa: BLE001
                ok = False; print(f"✗ {p}: {ex}")
        return 0 if ok else 1

    if not a.clip:
        ap.error("clip path required")
    mp4 = Path(a.clip).expanduser()
    logf = mp4.with_suffix(".posted.json")
    state = json.loads(logf.read_text()) if logf.exists() else {}

    def save():
        logf.write_text(json.dumps(state, indent=2))

    if a.delete:
        for p in plats:
            posts = state.get(p, {}).get("posts", [])
            if not posts:
                continue
            c = clients[p]()
            for post in reversed(posts):
                try:
                    c.delete(post); log(f"🗑  {p}: deleted {post.get('url')}")
                except Exception as ex:  # noqa: BLE001
                    log(f"✗ {p}: delete failed: {ex}")
            state.pop(p, None); save()
        return 0

    b = load_bundle(mp4)
    if not a.text:
        ap.error("--text is required (the caption for the first post)")
    caption = a.text.strip()
    if a.force:
        for p in plats: state.pop(p, None)

    problems = preview(b, caption, plats, state)
    if problems:
        for pr in problems: log(f"✗ {pr}")
        return 1
    if a.dry_run:
        return 0
    if not a.yes:
        if not sys.stdin.isatty():
            log("(preview only — rerun with --yes to post)"); return 0
        if input("Post this? [y/N] ").strip().lower() not in ("y", "yes"):
            log("cancelled"); return 0

    results, failed = {}, False
    for p in plats:
        entry = state.setdefault(p, {"posts": []})
        if len(entry["posts"]) >= 2:
            log(f"  {p}: already posted, skipping"); results[p] = entry; continue
        try:
            if p == "mastodon":
                post_mastodon(b, caption, entry["posts"], save, a.mastodon_visibility)
            else:
                post_bluesky(b, caption, entry["posts"], save)
            entry["posted_at"] = now_iso(); entry.pop("error", None); save()
        except Exception as ex:  # noqa: BLE001
            failed = True
            entry["error"] = str(ex); save()
            log(f"✗ {p}: {ex}")
        results[p] = entry

    print()
    for p, e in results.items():
        urls = [x.get("url") for x in e.get("posts", [])]
        print(f"{'✅' if len(urls) >= 2 else '⚠️ '} {p}: " + ("  ".join(u for u in urls if u) or e.get("error", "")))
    if a.json:
        print(json.dumps(results, indent=2))
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
