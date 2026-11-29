# Changelog

The notable changes in each release. The version numbers follow [Semantic Versioning](https://semver.org).

## Not released yet

## 1.0 Beta 2 — 2026-11-29

The first version that can update itself. [Download](https://github.com/mintshows/SongClips/releases/tag/v1.0-beta.2)

- **Check for Updates…** in the app menu, and an App Updates section in Settings. Song Clips checks GitHub once a day, and each update is signed (#176). Users of 1.0 beta must download this version by hand, because 1.0 beta has no updater.
- **TikTok** in Post in Browser, after Instagram (#177).
- **Post steps** are one checklist strip, with a "Next:" line that says what to do (#181).
- **X and Threads:** "New Post with Text" opens a new post with the caption and the links in it (#180).
- **Security:** the built-in browser gives the clip only to the site of the tab, and popups and alerts show their real host (#187).
- **Security:** yt-dlp ignores config files, and View Post opens only web links (#189).
- **Security:** the app checks its copy of yt-dlp before each run, a Release build uses only its own tools, and Bluesky sends the login token only over https (#193).
- The MIT license, a trademark note and the GRDB notice (#185).

## 1.0 beta — 2026-11-28

The first public beta, signed with a Developer ID and notarized.

- Find a song, choose the clip, style it and render it in 9:16, 1:1, 4:5 or 16:9.
- A library of clips, with search, Spotlight and Photos.
- Post Song Clip, with hashtags and streaming links.
- Direct posting to Bluesky and Mastodon.
- Post in Browser for X, Threads, Instagram and Facebook, with 3 steps.
