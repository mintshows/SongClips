# SocialSongClips

Make a short, shareable video clip of a song for social media.

This repository holds the original Python command-line scripts. A native macOS app (SwiftUI) is in progress. See the [milestones](../../milestones) for the plan.

## macOS app

The app is in `app/`. It needs no Python and no Homebrew. It bundles two tools: `yt-dlp` for the YouTube audio and `deno`, the JavaScript runtime that yt-dlp needs for YouTube.

The build gets the tools with `tools/fetch-helpers.sh` and puts them in `app/Helpers/`, which is not in git:

- **yt-dlp** is the latest stable release. A Release build checks for a newer one at each build, and a Debug build checks once a day. The script checks the file against the SHA-256 sums of the release. When `gpg` is installed, it also checks the signature of the sums with the yt-dlp signing key in `tools/yt-dlp-signing-key.asc`.
- **deno** has a fixed version and a fixed SHA-256 sum.

The first build downloads about 220 MB. Without network, a Debug build uses the Homebrew `yt-dlp` and `deno`, and a Release build stops with an error.

When the app opens, it copies the bundled yt-dlp to Application Support if the copy there is older. yt-dlp then updates itself there once a day.

Debug builds use an ad hoc signature, so they need no Apple account. [RELEASING.md](RELEASING.md) says how to make a release signed with Developer ID and notarized, with `tools/release.sh`.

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

## License

The code is under the [MIT license](LICENSE). The name "Song Clips", the app icon and the Mint Shows logo are not: see [TRADEMARKS.md](TRADEMARKS.md). The parts that come from other projects are in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
