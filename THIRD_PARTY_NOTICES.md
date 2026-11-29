# Third-party notices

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
