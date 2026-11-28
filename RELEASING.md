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
