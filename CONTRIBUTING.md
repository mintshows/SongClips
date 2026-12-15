# Contributing to Song Clips

Thank you for your help. This file says how to build the app, how to test it, and how to send a change.

## Before you start

- **A bug:** open an issue with the bug report form. Give the macOS version, the app version (Song Clips > About Song Clips) and the steps.
- **An idea or a larger change:** open an issue first, so we can agree on the design before you write code.
- **A security problem:** do not open a public issue. Read [SECURITY.md](SECURITY.md).

## Build and test

You need Xcode 27 or later.

```sh
sh tools/fetch-helpers.sh
cd app
xcodebuild -project SongClips.xcodeproj -scheme SongClips -destination 'platform=macOS' test
```

The tests use [Swift Testing](https://developer.apple.com/documentation/testing). They must pass before a pull request can merge.

### Rules for tests

- **No network.** A test uses a fake (see `app/SongClipsTests/PostingFakes.swift`) or a local `about:blank` page.
- **No real accounts.** A test never posts, logs in or registers an app on a real server.
- **No real data.** A test uses an in-memory database or a temporary folder. It never touches your library, your Keychain items, Photos or the Trash.

## Pull requests

- **One issue, one pull request.** Write `Closes #N` in the description.
- Keep the change small and on one topic.
- Add a test for a bug fix or a new behavior.
- Say in the description which checks you ran, and what you could not check.
- Do not change the version number. The maintainer does that for a release.

## Code style

- Swift 6 with strict concurrency. Keep UI code on the main actor.
- Follow the style of the file that you change.
- Write a short doc comment for each new type and for each function that is not obvious. Give the issue number when it helps, for example `(#168)`.
- Text in the app is short and plain. Use the same word for the same thing everywhere.

## Project layout

| Folder | What is in it |
| --- | --- |
| `app/SongClips/Engine` | Search, audio, lyrics, song links, rendering, and the yt-dlp and deno helpers |
| `app/SongClips/NewClip` | The window that makes a new clip |
| `app/SongClips/Library` | The library database and the Library screen |
| `app/SongClips/Share` | The Post Song Clip window |
| `app/SongClips/Posting` | Direct posting to Bluesky and Mastodon, and the Keychain |
| `app/SongClips/Browser` | Post in Browser for X, Threads, Instagram, TikTok and Facebook |
| `app/SongClipsTests` | The tests |
| `app/SongClipsPhone` | The iPhone app (personal build, #202). It also uses the shared files in `app/SongClips` |
| `app/SongClipsPhonePython` | The Python files of the iPhone app: yt-dlp calls and the JavaScriptCore challenge solver |
| `tools` | The scripts that get the helper tools and make a release |
| `brand` | The app icon and wordmark (not under the MIT license, see [TRADEMARKS.md](TRADEMARKS.md)) |

## Code for the Mac and the iPhone

The iPhone target uses the `app/SongClips` folder too, but not the Mac-only files: the Mac views, the Browser, Sparkle, the Dock and the helper programs. Xcode keeps this list in the target membership of each file (the exceptions of the `SongClips` folder for the `SongClipsPhone` target). When you add a file to `app/SongClips`, it goes into both targets.

- Use `PlatformImage`, `PlatformFont` and `PlatformColor` (`Engine/Platform.swift`) in shared code, not `NSImage`, `NSFont` and `NSColor`.
- Put a Mac-only part of a shared file in `#if os(macOS)`.
- Call yt-dlp through `YTDLP.output` and `YTDLP.download`. The Mac runs the yt-dlp program, and the iPhone runs yt-dlp in the embedded Python.
- Build both schemes before a pull request: `SongClips` and `SongClipsPhone`.

## License

When you send a pull request, you agree that your change is under the [MIT license](LICENSE) of this project.
