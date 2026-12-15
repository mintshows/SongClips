# Third-party notices

The code of this repository is under the MIT license ([LICENSE](LICENSE)). The names and logos
in [TRADEMARKS.md](TRADEMARKS.md) are not. This file lists the parts that come from other projects.

## Service and site icons

The streaming service icons in `app/SongClips/Assets.xcassets/ServiceIcons` and the social
site icons in `app/SongClips/Assets.xcassets/SiteIcons` come from
[Simple Icons](https://simpleicons.org) version 16.38.1. Simple Icons releases the SVG files
under [CC0 1.0](https://github.com/simple-icons/simple-icons/blob/develop/LICENSE.md).

The logos are trademarks of their owners. The app shows them only to identify the service or the
site. The use of an icon does not mean that its owner endorses this project. Before you use
an icon in another way, read the brand guidelines of its owner and the
[Simple Icons disclaimer](https://github.com/simple-icons/simple-icons/blob/develop/DISCLAIMER.md).

Streaming services: Spotify, Apple Music, YouTube Music, YouTube, TIDAL, Deezer, Pandora,
SoundCloud, Bandcamp.

Social sites: Bluesky, Mastodon, Threads, X, Facebook, Instagram, TikTok.

song.link and Amazon Music use SF Symbols.

## Swift packages

The app includes this package in its code.

| Package | Use | License |
| --- | --- | --- |
| [GRDB.swift](https://github.com/groue/GRDB.swift) 7.12.0 | The library database (SQLite) | MIT |

The license text of GRDB is in `app/SongClips/Licenses/GRDB-LICENSE.txt`, and in the app at
`Song Clips.app/Contents/Resources/GRDB-LICENSE.txt`:

```
Copyright (C) 2015-2025 Gwendal Roué

Permission is hereby granted, free of charge, to any person obtaining a copy of this software
and associated documentation files (the "Software"), to deal in the Software without
restriction, including without limitation the rights to use, copy, modify, merge, publish,
distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the
Software is furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all copies or
substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING
BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND
NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM,
DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
```

## Bundled tools

The macOS app bundles two command-line tools in `Song Clips.app/Contents/Helpers`.
`tools/fetch-helpers.sh` downloads them from their official releases at build time. The license texts are
in `Song Clips.app/Contents/Resources/HelperLicenses`.

| Tool | Use | License |
| --- | --- | --- |
| [yt-dlp](https://github.com/yt-dlp/yt-dlp) (`yt-dlp_macos`) | Finds and downloads the YouTube audio | [Unlicense](https://github.com/yt-dlp/yt-dlp/blob/master/LICENSE) |
| [deno](https://github.com/denoland/deno) | The JavaScript runtime that yt-dlp uses for YouTube | [MIT](https://github.com/denoland/deno/blob/main/LICENSE.md) |

The `yt-dlp_macos` file contains Python and other components under their own licenses. Their
texts are in `yt-dlp THIRD_PARTY_LICENSES.txt`, from the same yt-dlp release.

The app does not bundle ffmpeg. AVFoundation cuts the audio.

## iPhone app (personal build)

The iPhone app (`app/SongClipsPhone`, #202) cannot run other programs, so it embeds Python and
runs yt-dlp inside the app. `tools/fetch-ios-python.sh` downloads these parts, with fixed versions
and SHA-256 sums, into `app/PhonePython`, which is not in git. Each package keeps its license file
in the app, in `python/lib/python3.15/site-packages/<package>.dist-info`.

| Part | Use | License |
| --- | --- | --- |
| [Python for iOS](https://docs.python.org/3/using/ios.html) (`Python.xcframework`) | Runs yt-dlp in the app | [PSF License](https://docs.python.org/3/license.html) |
| [yt-dlp](https://github.com/yt-dlp/yt-dlp) (Python package) | Finds and downloads the YouTube audio | [Unlicense](https://github.com/yt-dlp/yt-dlp/blob/master/LICENSE) |
| [yt-dlp-ejs](https://github.com/yt-dlp/ejs) | The scripts that solve the YouTube challenges | [Unlicense, with MIT and ISC parts](https://github.com/yt-dlp/ejs/blob/main/LICENSE) |
| [certifi](https://github.com/certifi/python-certifi) | The web certificates for Python | [MPL-2.0](https://github.com/certifi/python-certifi/blob/master/LICENSE) |

The Python framework also contains OpenSSL, SQLite, libffi, XZ, bzip2 and zlib, under their own
licenses. Their texts are in the Python release.
