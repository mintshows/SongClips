#!/usr/bin/env python3
"""Makes and changes the Sparkle update feed (appcast.xml) of Song Clips (#176).

    python3 tools/appcast.py new FILE
        Makes an empty feed.

    python3 tools/appcast.py add FILE --build 2 --version 1.0 --stage beta \\
            --url https://github.com/.../Song-Clips-1.0-beta-2.dmg \\
            --length 123456 --signature BASE64 --notes notes.md
        Adds one version at the top of the feed. The build number must be higher than every
        build in the feed, because Sparkle compares CFBundleVersion.

    python3 tools/appcast.py latest FILE
        Prints the highest build number in the feed, or 0.

The feed is on the gh-pages branch, at https://mintshows.github.io/SocialSongClips/appcast.xml.
tools/publish-update.sh runs this script. The script uses only the Python standard library.
"""
from __future__ import annotations

import argparse
import html
import re
import sys
import xml.etree.ElementTree as ET
from datetime import datetime, timezone
from email.utils import format_datetime
from pathlib import Path

SPARKLE = "http://www.andymatuschak.org/xml-namespaces/sparkle"
ET.register_namespace("sparkle", SPARKLE)
TITLE = "Song Clips"
SITE = "https://github.com/mintshows/SocialSongClips"


def s(tag: str) -> str:
    return f"{{{SPARKLE}}}{tag}"


def new_feed() -> ET.ElementTree:
    rss = ET.Element("rss", {"version": "2.0"})
    channel = ET.SubElement(rss, "channel")
    ET.SubElement(channel, "title").text = TITLE
    ET.SubElement(channel, "link").text = SITE
    ET.SubElement(channel, "description").text = f"Updates of {TITLE}"
    ET.SubElement(channel, "language").text = "en"
    return ET.ElementTree(rss)


def read(path: Path) -> ET.ElementTree:
    tree = ET.parse(path)
    if tree.getroot().find("channel") is None:
        sys.exit(f"error: {path} has no <channel>.")
    return tree


def builds(tree: ET.ElementTree) -> list[int]:
    found = []
    for item in tree.getroot().iter("item"):
        text = item.findtext(s("version")) or ""
        if text.strip().isdigit():
            found.append(int(text))
    return found


def notes_html(markdown: str) -> str:
    """A small Markdown subset: paragraphs, "- " bullets, **bold** and `code`."""
    def inline(text: str) -> str:
        text = html.escape(text)
        text = re.sub(r"\*\*(.+?)\*\*", r"<b>\1</b>", text)
        return re.sub(r"`(.+?)`", r"<code>\1</code>", text)

    out, bullets, paragraph = [], [], []

    def flush() -> None:
        if paragraph:
            out.append("<p>" + inline(" ".join(paragraph)) + "</p>")
            paragraph.clear()
        if bullets:
            out.append("<ul>" + "".join(f"<li>{inline(b)}</li>" for b in bullets) + "</ul>")
            bullets.clear()

    for line in markdown.splitlines():
        line = line.strip()
        if line.startswith("#"):
            flush()
            out.append("<h3>" + inline(line.lstrip("#").strip()) + "</h3>")
        elif line.startswith(("- ", "* ")):
            if paragraph:
                flush()
            bullets.append(line[2:].strip())
        elif not line:
            flush()
        else:
            if bullets:
                flush()
            paragraph.append(line)
    flush()
    return "\n".join(out)


def display_version(version: str, stage: str) -> str:
    return f"{version} {stage}".strip()


def add(tree: ET.ElementTree, *, build: int, version: str, stage: str, url: str, length: int,
        signature: str, notes: str, minimum_system: str, date: datetime) -> None:
    existing = builds(tree)
    if existing and build <= max(existing):
        sys.exit(f"error: build {build} is not higher than build {max(existing)} in the feed. "
                 "Raise CURRENT_PROJECT_VERSION, then make the release again.")
    if not url.startswith("https://"):
        sys.exit("error: the download address must start with https://")
    channel = tree.getroot().find("channel")
    item = ET.Element("item")
    shown = display_version(version, stage)
    ET.SubElement(item, "title").text = f"Version {shown} ({build})"
    ET.SubElement(item, "pubDate").text = format_datetime(date)
    ET.SubElement(item, s("version")).text = str(build)
    ET.SubElement(item, s("shortVersionString")).text = shown
    ET.SubElement(item, s("minimumSystemVersion")).text = minimum_system
    if notes.strip():
        ET.SubElement(item, "description").text = notes_html(notes)
    ET.SubElement(item, "enclosure", {
        "url": url,
        "length": str(length),
        "type": "application/octet-stream",
        s("edSignature"): signature,
    })
    # The newest version goes first, after the channel details.
    position = next((i for i, child in enumerate(channel) if child.tag == "item"), len(channel))
    channel.insert(position, item)


def write(tree: ET.ElementTree, path: Path) -> None:
    ET.indent(tree, space="  ")
    tree.write(path, encoding="utf-8", xml_declaration=True)
    with path.open("a", encoding="utf-8") as f:
        f.write("\n")


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("new").add_argument("file", type=Path)
    commands.add_parser("latest").add_argument("file", type=Path)
    a = commands.add_parser("add")
    a.add_argument("file", type=Path)
    a.add_argument("--build", type=int, required=True)
    a.add_argument("--version", required=True)
    a.add_argument("--stage", default="")
    a.add_argument("--url", required=True)
    a.add_argument("--length", type=int, required=True)
    a.add_argument("--signature", required=True)
    a.add_argument("--notes", type=Path)
    a.add_argument("--minimum-system", default="15.0")
    a.add_argument("--date", help="ISO 8601 date and time; default now")
    args = parser.parse_args(argv)

    if args.command == "new":
        if args.file.exists():
            sys.exit(f"error: {args.file} exists.")
        write(new_feed(), args.file)
    elif args.command == "latest":
        print(max(builds(read(args.file)), default=0))
    else:
        tree = read(args.file)
        date = datetime.fromisoformat(args.date) if args.date else datetime.now(timezone.utc)
        notes = args.notes.read_text(encoding="utf-8") if args.notes else ""
        add(tree, build=args.build, version=args.version, stage=args.stage, url=args.url,
            length=args.length, signature=args.signature, notes=notes,
            minimum_system=args.minimum_system, date=date)
        write(tree, args.file)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
