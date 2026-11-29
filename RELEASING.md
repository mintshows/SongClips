# Releasing the macOS app

`tools/release.sh` makes a release in one step. It builds the app with Developer ID, with the hardened runtime, has Apple notarize it, staples the ticket to it, and puts it in a signed, notarized and stapled DMG.

Debug builds and the tests do not change. They use an ad hoc signature, so anyone can clone and build the app without an Apple account.

## One-time setup

You need a paid Apple Developer Program membership and these things on the Mac:

1. **A Developer ID Application certificate** in the login keychain, with its private key. Make it in Xcode > Settings > Accounts > Manage Certificates, or on developer.apple.com. Check it with:

   ```sh
   security find-identity -v -p codesigning
   ```

   The list must have one line with `Developer ID Application`. The script reads the identity and the team ID from that line, so they are not in any file. If the list has more than one, set `SONGCLIPS_SIGN_IDENTITY` to the SHA-1 hash of the one to use.

2. **An app-specific password** for your Apple ID. Make it at [account.apple.com](https://account.apple.com) > Sign-In and Security > App-Specific Passwords.

3. **A notarytool profile** in the keychain. Run this yourself in Terminal, with your Apple ID and your team ID:

   ```sh
   xcrun notarytool store-credentials songclips-notary --apple-id <apple-id> --team-id <team-id>
   ```

   notarytool asks for the app-specific password and keeps it in the keychain. Never put the password, the Apple ID or the team ID in a file of this repository, in a script, or in a chat. To use another profile name, set `SONGCLIPS_NOTARY_PROFILE`.

The first time the script signs, macOS can ask if `codesign` may use the key of the certificate. Click Always Allow.

4. **The Sparkle update key** (#176). Sparkle signs each update with an EdDSA key, and the app installs only updates with a valid signature. The private key is in the login keychain, and the public key is `SUPublicEDKey` in `app/SongClips-Info.plist`. To make a new key on a new Mac, run Sparkle's tool once (after a build has downloaded Sparkle):

   ```sh
   "$(find build app -path '*/Sparkle/bin/generate_keys' -type f | head -1)"
   ```

   **Keep a backup of the private key.** Without it, the apps that users have cannot get updates. Export it to a file, keep the file in a safe place (for example a password manager), and delete the file:

   ```sh
   "$(find build app -path '*/Sparkle/bin/generate_keys' -type f | head -1)" -x sparkle-private-key.txt
   ```

   To use the key on another Mac, import the file there with `generate_keys -f sparkle-private-key.txt`. Never commit the file, and never paste the key in a chat.

5. **GitHub Pages** for the update feed. After the first `tools/publish-update.sh`, open Settings > Pages of the repository and choose **Deploy from a branch**, branch `gh-pages`, folder `/ (root)`. The feed is then at `https://mintshows.github.io/SongClips/appcast.xml`. GitHub Pages and the DMG downloads work only when the repository is public.

   **Do not rename the repository or the account.** Each app has the feed address in its Info.plist, and GitHub Pages does not redirect to a new name. After a rename, the apps that people have cannot find updates.

## Making a release

From the repository root:

```sh
sh tools/release.sh
```

The script:

1. finds the Developer ID Application identity and the team ID in the keychain;
2. gets `yt-dlp` and `deno` with `tools/fetch-helpers.sh` when `app/Helpers/` does not have them;
3. archives the Release build. The build signs `yt-dlp` and `deno` in `Contents/Helpers` with the hardened runtime, a secure timestamp and the entitlements in `app/HelperEntitlements/`. The app gets `app/SongClips/SongClips.entitlements`;
4. checks the signatures: `codesign --verify --deep --strict`, and for each Mach-O file in the app the hardened runtime, a secure timestamp, the team, and no `get-task-allow`;
5. sends a zip of the app to the Apple notary service, waits for the result and staples the ticket to the app. When Apple refuses it, the script shows the notary log;
6. makes the DMG, for example `Song Clips 1.0 beta.dmg`, from the version and the `SCReleaseStage` of the app, then signs, notarizes and staples it;
7. checks the app and the DMG with Gatekeeper (`spctl`).

Before step 4, the script signs the helper programs inside `Sparkle.framework` (Autoupdate, Updater.app and the XPC services) with the Developer ID, then signs the app again. Notarization needs our signature on every program in the app.

Everything goes to `build/release/`, which git ignores. The build log is `build/release/xcodebuild.log`.

### Without notarization

```sh
sh tools/release.sh --no-notarize
```

This does steps 1 to 4 only. Nothing goes to Apple, and the script makes no DMG. Use it to check the build and the signatures. Gatekeeper refuses the app on other Macs, because it is not notarized.

### Settings

| Variable | Use |
| --- | --- |
| `SONGCLIPS_SIGN_IDENTITY` | The identity to use, by its SHA-1 hash or its name, when the keychain has more than one. |
| `SONGCLIPS_TEAM_ID` | The team ID, when the name of the identity does not have it. |
| `SONGCLIPS_NOTARY_PROFILE` | The notarytool profile. The default is `songclips-notary`. |

## Publishing an update

Users get the new version with **Check for Updates…** in the app menu, or once a day when automatic checks are on. Sparkle compares the build number (`CFBundleVersion`), so each release needs a higher build number.

1. In Xcode, raise **Build** (`CURRENT_PROJECT_VERSION`) by 1 for the SongClips target. Give each release a new label: change `SCReleaseStage` in `app/SongClips-Info.plist` (for example from `Beta 2` to `Beta 3`, or to an empty value for the final release), and **Version** (`MARKETING_VERSION`) when it changes. The tag comes from the version and the stage: `1.0` and `Beta 2` give `v1.0-beta.2`. Merge this change with a PR.
2. Make the release: `sh tools/release.sh`.
3. Write the release notes in a Markdown file, for example `build/release/notes.md`. Short paragraphs and `- ` bullets show best in the update window.
4. Try it on this Mac first, with nothing published:

   ```sh
   sh tools/publish-update.sh --notes build/release/notes.md --dry-run
   ```

5. Publish:

   ```sh
   sh tools/publish-update.sh --notes build/release/notes.md
   ```

   The script makes the GitHub release (for example `v1.0-beta.2`, a pre-release when the app has a stage) with the DMG, signs the DMG with the Sparkle key, adds the version to `appcast.xml` and pushes it to the `gh-pages` branch.

6. Check the feed in a browser after a few minutes, then use **Check for Updates…** in an older version of the app.

`tools/appcast.py` makes and changes the feed. The newest version is first, and the older versions stay in the feed.

## Checking the result

```sh
spctl -a -vv -t execute "build/release/Song Clips.app"
spctl -a -vv -t open --context context:primary-signature "build/release/Song Clips 1.0 beta.dmg"
xcrun stapler validate "build/release/Song Clips 1.0 beta.dmg"
codesign -dv --entitlements - "build/release/Song Clips.app/Contents/Helpers/deno"
```

`spctl` must say `accepted` and `source=Notarized Developer ID`. Then copy the DMG to another Mac, or download it from the release page, and open the app there. The first time, macOS must say that the app comes from the internet, not that it cannot check it.

The bundled tools must run with the hardened runtime:

```sh
"build/release/Song Clips.app/Contents/Helpers/yt-dlp" --version
"build/release/Song Clips.app/Contents/Helpers/deno" eval 'console.log(1 + 1)'
```

## The entitlements

The app is not sandboxed. The hardened runtime allows only what these files list:

| File | Entitlement | Why |
| --- | --- | --- |
| `app/SongClips/SongClips.entitlements` | `com.apple.security.personal-information.photos-library` | The app saves clips to Photos and adds them to its own album. |
| `app/HelperEntitlements/deno.entitlements` | `com.apple.security.cs.allow-jit`, `com.apple.security.cs.allow-unsigned-executable-memory` | V8 compiles JavaScript at run time. The arm64 code uses `MAP_JIT`. The x86_64 code does not, and it stops at start without the second key. |
| `app/HelperEntitlements/yt-dlp.entitlements` | `com.apple.security.cs.disable-library-validation` | The PyInstaller build unpacks Python into a temporary folder and loads it. Those libraries have the ad hoc signatures of the yt-dlp build, not our team. |

The app copies `yt-dlp` to Application Support and updates that copy with `yt-dlp -U`. The update replaces our signature with the one of the yt-dlp project. That is fine: the hardened runtime of the app does not limit the tools it runs.
