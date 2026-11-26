# SocialSongClips

Make a short, shareable video clip of a song for social media.

This repository holds the original Python command-line scripts. A native macOS app (SwiftUI) is in progress. See the [milestones](../../milestones) for the plan.

## macOS app

The app is in `app/`. It needs no Python and no Homebrew. It bundles two tools: `yt-dlp` for the YouTube audio and `deno`, the JavaScript runtime that yt-dlp needs for YouTube. The app updates yt-dlp once a day.

Before you build the app, download the two tools one time:

```sh
sh tools/fetch-helpers.sh
```

The script checks the SHA-256 sums and puts the tools in `app/Helpers/`, which is not in git. Then open `app/SongClips.xcodeproj` in Xcode. A Debug build without the tools uses the Homebrew `yt-dlp` and `deno`. A Release build stops with an error.

## Scripts

| Script | What it does |
| --- | --- |
| `songclip.py` | Finds the song on YouTube, cuts N seconds at a start time, and renders a vertical or square MP4 with the album art. |
| `songlinks.py` | Collects streaming links (Spotify, Apple Music, YouTube, and more) for a song. |
| `songpost.py` | Posts the clip to Mastodon and Bluesky as a two-post thread: the clip, then a reply with the links and the album art. |

Run each script with `--help` for its options.

### Requirements

- macOS
- Python 3 with Pillow
- `yt-dlp` and `ffmpeg` (`brew install yt-dlp ffmpeg`)

### Credentials

`songpost.py` and the optional Spotify lookup in `songlinks.py` read credentials from a `.env` file next to the scripts, or from the macOS Keychain. The `.env` file is in `.gitignore`. Never commit it. See the docstring at the top of `songpost.py` for the keys.
