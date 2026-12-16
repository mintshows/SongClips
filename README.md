# Song Clips

**Song Clips** is a macOS app that makes a short video clip of a song for social media. You find a song, choose the part to share, and the app renders a video with the album art, the song title and, if you want, the lyrics. Then you post the clip to Bluesky and Mastodon directly, or to X, Threads, Instagram, TikTok and Facebook in a built-in browser.

The app is in **beta**.

## Download

Get the newest version from [Releases](../../releases). Open the DMG and drag **Song Clips** to Applications.

The app is signed with a Developer ID and notarized by Apple.

**Requirements:** macOS 15 or later, on Apple silicon or Intel.

## Features

- **Find a song** by name. The app searches YouTube and the Apple Music catalog, and gets the album art.
- **Choose the clip:** a start time and a length of 15, 30 or 60 seconds, with a waveform and a preview.
- **Style the video:** 9:16, 1:1, 4:5 or 16:9, with the cover, the title and optional synced lyrics.
- **Library** of your clips, with search, groups by format, Spotlight and Photos.
- **Post Song Clip:** write the caption, add hashtags and the streaming links (Spotify, Apple Music, YouTube Music, Deezer and more, through song.link).
- **Direct posting** to Bluesky and Mastodon, as a thread: the clip, then a reply with the links.
- **Post in Browser** for X, Threads, Instagram, TikTok and Facebook: 3 steps show you how to post, and the app gives the site the video when it asks for a file.

## Privacy

Song Clips has no account, no analytics and no tracking.

- **Your library** stays on your Mac, in `~/Library/Application Support/io.github.mintshows.SongClips/`.
- **Your logins** (the Bluesky app password, the Mastodon token and optional Spotify keys) stay in your macOS Keychain.
- **The built-in browser** keeps its own sign-ins, like Safari does. The sites see a normal Safari browser.
- **Photos:** the app saves each new clip to Photos, in its own album. You can turn this off in Settings.

The app contacts these services, and only when you use the feature that needs them:

| Service | Why |
| --- | --- |
| YouTube (through [yt-dlp](https://github.com/yt-dlp/yt-dlp)) | Search, and the audio of the song |
| iTunes Search API | Song details and album art |
| song.link, Deezer, MusicBrainz | Links to the song on the streaming services |
| Spotify Web API (optional, with your own keys) | Better Spotify links |
| [LRCLIB](https://lrclib.net) | Synced lyrics |
| Bluesky, Mastodon | Direct posting, after you log in |
| X, Threads, Instagram, TikTok, Facebook | Only in the built-in browser, when you open the site |
| GitHub (yt-dlp releases) | A daily check for a newer yt-dlp |

## Music rights

Song Clips helps you share a short part of a song that you like. **You** are responsible for what you post. Make sure that you have the right to use the music, and follow the terms of YouTube and of the sites where you post. Many sites mute or remove clips with copyrighted music.

## Build from source

You need Xcode 27 or later.

```sh
git clone https://github.com/mintshows/SongClips.git
cd SongClips
sh tools/fetch-helpers.sh      # downloads yt-dlp and deno into app/Helpers (about 220 MB)
open app/SongClips.xcodeproj
```

Then build and run the **SongClips** scheme. A Debug build uses an ad hoc signature, so you need no Apple account.

The app bundles two tools, so it needs no Python and no Homebrew:

- **yt-dlp** finds the song and downloads its audio. The build gets the latest stable release and checks it against the SHA-256 sums of the release. When `gpg` is installed, it also checks the signature of the sums with the yt-dlp signing key in `tools/yt-dlp-signing-key.asc`. A Release build checks for a newer yt-dlp at each build, and a Debug build once a day.
- **deno** is the JavaScript runtime that yt-dlp needs for YouTube. It has a fixed version and a fixed SHA-256 sum.

When the app opens, it copies the bundled yt-dlp to Application Support if the copy there is older. yt-dlp then updates itself there once a day.

Run the tests:

```sh
cd app
xcodebuild -project SongClips.xcodeproj -scheme SongClips -destination 'platform=macOS' test
```

[RELEASING.md](RELEASING.md) says how to make a release that is signed with a Developer ID and notarized.

### iPhone app (personal build)

The **SongClipsPhone** scheme builds an iPhone version for your own phone (#202). It finds a song, downloads its audio, makes the clip with the same engine as the Mac app, and keeps it in its own library. It is not on the App Store. An iPhone app cannot run other programs, so it embeds the official Python for iOS and runs yt-dlp inside the app. A small yt-dlp plugin solves the YouTube challenges with JavaScriptCore, in place of deno.

The first build runs `tools/fetch-ios-python.sh`, which downloads Python, yt-dlp, yt-dlp-ejs and certifi (about 90 MB) into `app/PhonePython`. All versions are fixed and checked with SHA-256 sums.

The iPhone app has the main features of the Mac app: the editor with the lyric lane, the lyrics editor, the looks and templates, your own photo, the Library, and posting. Bluesky and Mastodon post directly. For the other sites, the app copies the text and opens the share sheet with the video. Settings › YouTube Engine can get a newer yt-dlp from PyPI. The download is checked with its SHA-256 sum from PyPI. The update loads at the next start of the app. If it does not load, the app uses the yt-dlp that it came with.

```sh
cd app
xcodebuild -project SongClips.xcodeproj -scheme SongClipsPhone -destination 'platform=iOS Simulator,name=iPhone 17' build
```

To install it on your own iPhone, run `sh tools/install-phone.sh`. The script builds with your developer team, installs the app and opens it. The help at the top of the script lists the one-time setup: an Xcode account, Developer Mode on the iPhone, and one cable connection. With a paid team, the install lasts one year.

## Contributing

Bug reports and ideas are welcome in [Issues](../../issues). Read [CONTRIBUTING.md](CONTRIBUTING.md) before you open a pull request. To report a security problem, read [SECURITY.md](SECURITY.md).

## Command-line scripts

The repository started as three Python scripts. They still work, but the app replaces them.

| Script | What it does |
| --- | --- |
| `songclip.py` | Finds the song on YouTube, cuts N seconds at a start time, and renders a vertical or square MP4 with the album art. |
| `songlinks.py` | Collects streaming links (Spotify, Apple Music, YouTube and more) for a song. |
| `songpost.py` | Posts the clip to Mastodon and Bluesky as a two-post thread: the clip, then a reply with the links and the album art. |

They need macOS, Python 3 with Pillow, and `yt-dlp` and `ffmpeg` (`brew install yt-dlp ffmpeg`). Run each script with `--help` for its options.

`songpost.py` and the optional Spotify lookup in `songlinks.py` read credentials from a `.env` file next to the scripts, or from the macOS Keychain. The `.env` file is in `.gitignore`. Never commit it. The docstring at the top of `songpost.py` lists the keys.

## License

The code is under the [MIT license](LICENSE). The name "Song Clips", the app icon and the Mint Shows logo are not: see [TRADEMARKS.md](TRADEMARKS.md). The parts that come from other projects are in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

Song Clips is made by [Mint Shows](https://mintshows.com).
