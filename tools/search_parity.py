#!/usr/bin/env python3
"""Writes app/SongClipsTests/SearchParityData.swift: inputs for the Swift search code
(SongSearch.swift) and the results of the same functions in songclip.py.

Run it again after a change to the ranking or the name parsing in songclip.py:

    python3 tools/search_parity.py

The "real" inputs are YouTube search results that yt-dlp returned on 2026-11-26.
"""
from __future__ import annotations

import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))
import songclip  # noqa: E402

REAL = json.loads(r"""
{
 "radiohead": [
  {
   "id": "9FKzTblm37g",
   "title": "Guitar Teacher REACTS: RADIOHEAD - Weird Fishes / Arpeggi (From the Basement) LIVE 4K",
   "channel": "Michael Palmisano",
   "uploader": "Michael Palmisano",
   "duration": 1330
  },
  {
   "id": "ZP95RRPlMTk",
   "title": "Radiohead - Weird Fishes/Arpeggi [HD]",
   "channel": "ExoArchive",
   "uploader": "ExoArchive",
   "duration": 320
  },
  {
   "id": "FcANFVcJeOM",
   "title": "Radiohead - Weird Fishes/Arpeggi (Scotch Mist)",
   "channel": "Radiohead",
   "uploader": "Radiohead",
   "duration": 330
  },
  {
   "id": "pcEJyvv6_kc",
   "title": "Weird Fishes/Arpeggi | Radiohead | From The Basement",
   "channel": "From The Basement",
   "uploader": "From The Basement",
   "duration": 339
  },
  {
   "id": "TNRCvG9YtYI",
   "title": "Radiohead - Weird Fishes -  by Tobias Stretch",
   "channel": "Radiohead",
   "uploader": "Radiohead",
   "duration": 356
  },
  {
   "id": "V_Ydoe4Q-Gg",
   "title": "Radiohead - Weird Fishes / Arpeggi",
   "channel": "noah2413",
   "uploader": "noah2413",
   "duration": 318
  },
  {
   "id": "EmIxWiDzljU",
   "title": "Weird Fishes Guitar Tutorial   Radiohead",
   "channel": "Marin Music Center",
   "uploader": "Marin Music Center",
   "duration": 1476
  },
  {
   "id": "-PDGrYjFg0c",
   "title": "Radiohead - Weird Fishes / Arpeggi (Lyrics On Screen)",
   "channel": "TheLampard80",
   "uploader": "TheLampard80",
   "duration": 319
  },
  {
   "id": "XtxEuJp1s-Y",
   "title": "Radiohead | Weird Fishes / Arpeggi (Unofficial Remaster)",
   "channel": "Abstraction Audio",
   "uploader": "Abstraction Audio",
   "duration": 320
  },
  {
   "id": "KAQS7NsF_4g",
   "title": "radiohead • weird fishes/arpeggi || sub español • lyrics",
   "channel": "1997us",
   "uploader": "1997us",
   "duration": 318
  },
  {
   "id": "1YwMPX858PA",
   "title": "Radiohead – Weird Fishes / Arpeggi (early)",
   "channel": "Daniel Stashkin",
   "uploader": "Daniel Stashkin",
   "duration": 342
  }
 ],
 "phoebe": [
  {
   "id": "9sfYpolGCu8",
   "title": "Phoebe Bridgers - Motion Sickness (Official Video)",
   "channel": "Phoebe Bridgers",
   "uploader": "Phoebe Bridgers",
   "duration": 238
  },
  {
   "id": "b-d3dnxVgjQ",
   "title": "Motion Sickness - Phoebe Bridgers",
   "channel": "Chickadee Records",
   "uploader": "Chickadee Records",
   "duration": 230
  },
  {
   "id": "Y1GEpbDRlUM",
   "title": "Phoebe Bridgers - Motion Sickness (Lyrics)",
   "channel": "InvertOG",
   "uploader": "InvertOG",
   "duration": 230
  },
  {
   "id": "EgQQkQrPJ2I",
   "title": "Phoebe Bridgers - Motion Sickness (Live on KEXP)",
   "channel": "KEXP",
   "uploader": "KEXP",
   "duration": 280
  },
  {
   "id": "-hLJNZSIwP8",
   "title": "Phoebe Bridgers: NPR Music Tiny Desk Concert",
   "channel": "NPR Music",
   "uploader": "NPR Music",
   "duration": 751
  },
  {
   "id": "-HuTz2w4e5A",
   "title": "Phoebe Bridgers - \"Motion Sickness\" (XPoNential Music Festival 2018)",
   "channel": "WXPN",
   "uploader": "WXPN",
   "duration": 257
  },
  {
   "id": "4EKR01aEFE0",
   "title": "Phoebe Bridgers - Motion Sickness (Live at The Current)",
   "channel": "The Current",
   "uploader": "The Current",
   "duration": 261
  },
  {
   "id": "V2TdvGAdMsA",
   "title": "Phoebe Bridgers - Motion Sickness - Live Red Rocks Unpaused",
   "channel": "Joel Rosa",
   "uploader": "Joel Rosa",
   "duration": 239
  }
 ],
 "oasis": [
  {
   "id": "TDe1DqxwJoc",
   "title": "Oasis - Live Forever (Official HD Remastered Video)",
   "channel": "Oasis",
   "uploader": "Oasis",
   "duration": 278
  },
  {
   "id": "485CSGur7YE",
   "title": "Live Forever (Remastered)",
   "channel": "Oasis",
   "uploader": "Oasis",
   "duration": 277
  },
  {
   "id": "6qTPl5Do8mQ",
   "title": "Oasis - Live Forever (Official Video - US Version)",
   "channel": "Oasis",
   "uploader": "Oasis",
   "duration": 282
  },
  {
   "id": "MM6XG1DOwrs",
   "title": "Oasis - Live Forever (Acoustic) MTV 1994 (HD)",
   "channel": "OasisOfficialMusic",
   "uploader": "OasisOfficialMusic",
   "duration": 278
  },
  {
   "id": "5CK4kpg2IV0",
   "title": "Oasis - \"Live Forever\" (1995) | Live On Letterman",
   "channel": "Letterman",
   "uploader": "Letterman",
   "duration": 278
  },
  {
   "id": "sZvt2bteU6k",
   "title": "Oasis - Live Forever (Lyrics) (From Fountain of Youth)",
   "channel": "sleepy cat",
   "uploader": "sleepy cat",
   "duration": 277
  },
  {
   "id": "Th-IHpLgH_8",
   "title": "Oasis - Live Forever (Live)",
   "channel": "Oasis",
   "uploader": "Oasis",
   "duration": 254
  },
  {
   "id": "O3Svwhu_ZMo",
   "title": "Live Forever",
   "channel": "Oasis",
   "uploader": "Oasis",
   "duration": 277
  }
 ]
}
""")


def entry(title, channel=None, duration=None, uploader=None, id=None):
    return {"id": id or f"x{abs(hash(title)) % 10**8}", "title": title, "channel": channel,
            "uploader": uploader, "duration": duration}


RANKINGS = [
    ("Radiohead", "Weird Fishes/Arpeggi", 318.187, REAL["radiohead"]),
    ("Radiohead", "Weird Fishes/Arpeggi", 0, REAL["radiohead"]),
    ("Phoebe Bridgers", "Motion Sickness", 229.973, REAL["phoebe"]),
    ("Oasis", "Live Forever", 276.96, REAL["oasis"]),
    ("Beyoncé", "Halo", 261.5, [
        entry("Beyoncé - Halo (Official Audio)", "Beyoncé - Topic", 261, id="a1"),
        entry("BEYONCE - HALO (Sped Up)", "speedy", 200, id="a2"),
        entry("Halo 1 Hour Loop", "loops", 3600, id="a3"),
        entry("Beyoncé - Halo", "BeyonceVEVO", 274, id="a4"),
        entry("Halo (Unofficial Video)", None, 40, uploader="fan", id="a5"),
        entry("Beyoncé - Halo (Live 2009)", "", 300, uploader="Beyoncé", id="a6"),
        entry("Halo", "Beyonce", 249, id="a7"),
        entry("halo", "beyonce", 249, id="a8"),
        entry("Halo - Piano Version Tutorial", "Keys", None, id="a9"),
        entry(None, None, None, id="a10"),
    ]),
    ("Massive Attack", "Teardrop (Remix)", 0, [
        entry("Massive Attack - Teardrop (Remix)", "MassiveAttackVEVO", 330, id="b1"),
        entry("Massive Attack - Teardrop (Cover) Lyrics", "someone", 331, id="b2"),
        entry("Massive Attack - Teardrop [Official Video] 1998", "Massive Attack", 330, id="b3"),
        entry("Teardrop – Massive Attack | Live at Glastonbury", "BBC Music", 359, id="b4"),
    ]),
    ("", "", 100, [entry("Anything", "Anyone", 100, id="c1"), entry("Other", "", 91, id="c2")]),
]

NAMES = [{"title": e["title"], "channel": e["channel"], "uploader": e["uploader"]}
         for group in REAL.values() for e in group] + [
    {"title": "Ignored", "artist": "Radiohead, Someone", "track": " Nude "},
    {"title": "Song Title", "channel": "Some Artist - Topic"},
    {"title": "Artist: The Song (Official Video)", "channel": "x"},
    {"title": "Big Thief “Not” live at Bonnaroo", "channel": "Big Thief"},
    {"title": "Not // Live in Paris", "channel": "Big Thief"},
    {"title": "Song Name ft. Guest - Remix", "channel": "Chan"},
    {"title": "Song Name feat. Guest", "channel": "Chan"},
    {"title": "Liverpool Song", "channel": "Band"},
    {"title": '"Quoted Song" by nobody', "channel": "The Channel"},
    {"title": "Artist — Song ｜ Session", "uploader": "Up"},
    {"title": "", "channel": None},
]


def main() -> int:
    rankings = []
    for artist, song, secs, entries in RANKINGS:
        entries = [dict(e) for e in entries]
        for e in entries:
            e["_score"] = songclip.score(e, artist, song, secs)
        ranked = sorted(entries, key=lambda e: e["_score"], reverse=True)
        rankings.append({
            "artist": artist, "song": song, "albumSeconds": secs,
            "entries": [{k: v for k, v in e.items() if not k.startswith("_")} for e in entries],
            "expected": [{"id": e["id"], "score": e["_score"], "live": songclip.is_live_version(e.get("title") or ""),
                          "badges": songclip.badges(e, song, secs)} for e in ranked],
        })
    names = []
    for info in NAMES:
        artist, song = songclip.names_from_video(info)
        names.append({"video": info, "artist": artist, "song": song})
    data = json.dumps({"rankings": rankings, "names": names}, ensure_ascii=False, indent=1)
    assert '"""#' not in data
    out = ROOT / "app/SongClipsTests/SearchParityData.swift"
    out.write_text("// Written by tools/search_parity.py from songclip.py. Do not edit.\n\n"
                   "let searchParityJSON = #\"\"\"\n" + data + "\n\"\"\"#\n")
    print(f"wrote {out.relative_to(ROOT)}: {len(rankings)} rankings, {len(names)} names")
    return 0


if __name__ == "__main__":
    sys.exit(main())
