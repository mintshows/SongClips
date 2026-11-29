#!/bin/bash
# Makes a release of the macOS app: signed with Developer ID, with the hardened runtime,
# notarized and stapled, in a signed, notarized and stapled DMG (issue #154). RELEASING.md
# has the one-time setup.
#
#   sh tools/release.sh                 build, check, notarize, staple, make the DMG
#   sh tools/release.sh --no-notarize   build and check the signatures only; nothing goes to Apple
#
# The script finds the signing identity and the team ID in the keychain. Nothing personal is
# in this file. Optional settings:
#
#   SONGCLIPS_SIGN_IDENTITY   the identity, when the keychain has more than one Developer ID
#                             Application identity (its name or its SHA-1 hash)
#   SONGCLIPS_TEAM_ID         the team ID, when it is not in the name of the identity
#   SONGCLIPS_NOTARY_PROFILE  the notarytool keychain profile (default: songclips-notary)
#
# Everything goes to build/release/ (git ignores build/).
if [ -z "${BASH_VERSION:-}" ] || shopt -oq posix; then exec /bin/bash "$0" "$@"; fi  # for sh tools/release.sh
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
OUT="$ROOT/build/release"
NOTARY_PROFILE="${SONGCLIPS_NOTARY_PROFILE:-songclips-notary}"
NOTARIZE=yes

for arg in "$@"; do
    case "$arg" in
        --no-notarize) NOTARIZE=no ;;
        -h|--help) awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 { exit }' "$0"; exit 0 ;;
        *) echo "error: unknown option: $arg (see --help)" >&2; exit 2 ;;
    esac
done

step() { printf '\n==> %s\n' "$*"; }
fail() { echo "error: $*" >&2; exit 1; }
# Shows the end of an ID, so that logs people paste into issues do not show the whole team ID.
masked() { printf '…%s' "${1: -4}"; }

# MARK: The signing identity

step "Finding the Developer ID Application identity"
IDENTITIES=$(security find-identity -v -p codesigning | grep '"Developer ID Application: ' || true)
if [ -n "${SONGCLIPS_SIGN_IDENTITY:-}" ]; then
    LINE=$(printf '%s\n' "$IDENTITIES" | grep -F -- "$SONGCLIPS_SIGN_IDENTITY" || true)
    [ -n "$LINE" ] || fail "SONGCLIPS_SIGN_IDENTITY matches no valid Developer ID Application identity in the keychain."
else
    LINE=$IDENTITIES
fi
COUNT=$(printf '%s\n' "$LINE" | grep -c . || true)
[ "$COUNT" -ge 1 ] || fail "The keychain has no valid Developer ID Application identity. RELEASING.md says how to get one."
[ "$COUNT" -eq 1 ] || fail "The keychain has $COUNT Developer ID Application identities. Set SONGCLIPS_SIGN_IDENTITY to the SHA-1 hash of one (security find-identity -v -p codesigning)."
# A line is: 1) <SHA-1> "Developer ID Application: <name> (<team ID>)"
IDENTITY_HASH=$(printf '%s\n' "$LINE" | awk '{ print $2 }')
IDENTITY_NAME=$(printf '%s\n' "$LINE" | sed -n 's/^[^"]*"\(.*\)"$/\1/p')
TEAM_ID=${SONGCLIPS_TEAM_ID:-$(printf '%s\n' "$LINE" | sed -n 's/.*(\([A-Z0-9]\{10\}\))"$/\1/p')}
[ -n "$TEAM_ID" ] || fail "The name of the identity has no team ID. Set SONGCLIPS_TEAM_ID."
echo "Developer ID Application identity found, team $(masked "$TEAM_ID")."

# MARK: The helper tools

if [ ! -x "$ROOT/app/Helpers/yt-dlp" ] || [ ! -x "$ROOT/app/Helpers/deno" ]; then
    step "Getting the helper tools"
    sh "$ROOT/tools/fetch-helpers.sh"
fi

# MARK: The archive

step "Building the archive (Release)"
rm -rf "$OUT"
mkdir -p "$OUT"
ARCHIVE="$OUT/SongClips.xcarchive"
LOG="$OUT/xcodebuild.log"
# The build phase "Copy helper tools" signs yt-dlp and deno with the same identity, with
# the hardened runtime, a timestamp and app/HelperEntitlements.
if ! xcodebuild archive \
    -project "$ROOT/app/SongClips.xcodeproj" \
    -scheme SongClips \
    -configuration Release \
    -destination 'generic/platform=macOS' \
    -derivedDataPath "$OUT/DerivedData" \
    -archivePath "$ARCHIVE" \
    CODE_SIGN_STYLE=Manual \
    CODE_SIGN_IDENTITY="$IDENTITY_NAME" \
    DEVELOPMENT_TEAM="$TEAM_ID" \
    PROVISIONING_PROFILE_SPECIFIER= \
    CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO \
    OTHER_CODE_SIGN_FLAGS=--timestamp \
    > "$LOG" 2>&1; then
    grep -E 'error:|\*\* ARCHIVE FAILED' "$LOG" | tail -20 >&2 || true
    fail "xcodebuild archive failed. The full log is in $LOG"
fi
echo "Archive: $ARCHIVE"

# The product name can change (SongClips.app, Song Clips.app), so the script looks for it.
shopt -s nullglob
APPS=("$ARCHIVE"/Products/Applications/*.app)
shopt -u nullglob
[ "${#APPS[@]}" -eq 1 ] || fail "Expected one app in $ARCHIVE/Products/Applications, found ${#APPS[@]}."
APP_NAME=$(basename "${APPS[0]}")
APP="$OUT/$APP_NAME"
ditto "${APPS[0]}" "$APP"
echo "App: $APP"

# MARK: Sparkle

# Sparkle (#176) has helper programs in its framework: Autoupdate, Updater.app and two XPC
# services. They come with the signature of the Sparkle project, and notarization needs ours,
# with the hardened runtime and a timestamp. The order is from the inside out, then the app again,
# because the signature of the app covers the framework.
SPARKLE="$APP/Contents/Frameworks/Sparkle.framework"
if [ -d "$SPARKLE" ]; then
    step "Signing the Sparkle helpers"
    resign() { codesign --force --sign "$IDENTITY_HASH" --options runtime --timestamp "$@"; }
    B="$SPARKLE/Versions/B"
    [ -d "$B/XPCServices/Installer.xpc" ] && resign "$B/XPCServices/Installer.xpc"
    [ -d "$B/XPCServices/Downloader.xpc" ] && resign --preserve-metadata=entitlements "$B/XPCServices/Downloader.xpc"
    [ -f "$B/Autoupdate" ] && resign "$B/Autoupdate"
    [ -d "$B/Updater.app" ] && resign "$B/Updater.app"
    resign "$SPARKLE"
    resign --entitlements "$ROOT/app/SongClips/SongClips.entitlements" "$APP"
    echo "Sparkle and the app are signed again."
fi

# MARK: The version

PLIST="$APP/Contents/Info.plist"
plist_value() { /usr/libexec/PlistBuddy -c "Print :$1" "$PLIST" 2>/dev/null || true; }
VERSION=$(plist_value CFBundleShortVersionString)
[ -n "$VERSION" ] || fail "The app has no CFBundleShortVersionString."
STAGE=$(plist_value SCReleaseStage)
DISPLAY_NAME=$(plist_value CFBundleDisplayName)
[ -n "$DISPLAY_NAME" ] || DISPLAY_NAME=${APP_NAME%.app}
RELEASE_NAME="$DISPLAY_NAME $VERSION${STAGE:+ $STAGE}"
echo "Version: $VERSION${STAGE:+ ($STAGE)}"

# MARK: The signature checks

step "Checking the signatures"
codesign --verify --deep --strict --verbose=2 "$APP"

# Every Mach-O file in the bundle needs the hardened runtime, a secure timestamp and our team.
# Notarization refuses the get-task-allow entitlement, so the check refuses it too.
PROBLEMS=0
CHECKED=0
while IFS= read -r -d '' file; do
    case "$(file -b "$file")" in
        *Mach-O*) ;;
        *) continue ;;
    esac
    CHECKED=$((CHECKED + 1))
    rel=${file#"$APP"/}
    info=$(codesign -dvvv "$file" 2>&1 || true)
    if ! printf '%s\n' "$info" | grep -q '^CodeDirectory .*flags=.*runtime'; then
        echo "  no hardened runtime: $rel"; PROBLEMS=$((PROBLEMS + 1))
    fi
    if ! printf '%s\n' "$info" | grep -q '^Timestamp='; then
        echo "  no secure timestamp: $rel"; PROBLEMS=$((PROBLEMS + 1))
    fi
    if ! printf '%s\n' "$info" | grep -qx "TeamIdentifier=$TEAM_ID"; then
        echo "  not signed by the team: $rel"; PROBLEMS=$((PROBLEMS + 1))
    fi
    if codesign -d --entitlements - --xml "$file" 2>/dev/null | grep -q 'com.apple.security.get-task-allow'; then
        echo "  has get-task-allow: $rel"; PROBLEMS=$((PROBLEMS + 1))
    fi
done < <(find "$APP" -type f -print0)
[ "$CHECKED" -gt 0 ] || fail "The app has no Mach-O files."
[ "$PROBLEMS" -eq 0 ] || fail "$PROBLEMS signature problems in $CHECKED Mach-O files."
echo "All $CHECKED Mach-O files have the hardened runtime, a secure timestamp and the team signature."

if [ "$NOTARIZE" = no ]; then
    step "Done, without notarization"
    echo "The app is signed but not notarized: $APP"
    echo "Gatekeeper refuses it on other Macs until it is notarized. Run the script without --no-notarize for a release."
    exit 0
fi

# MARK: Notarization

notarize() {  # notarize FILE: submits the file, waits for the result, shows the log on failure.
    local file=$1 result id status
    result="$OUT/notary-$(basename "$file").plist"
    echo "Submitting $(basename "$file") to the Apple notary service (profile $NOTARY_PROFILE). This takes a few minutes."
    if ! xcrun notarytool submit "$file" --keychain-profile "$NOTARY_PROFILE" --wait \
        --output-format plist > "$result"; then
        echo "notarytool submit did not finish. Check the profile: xcrun notarytool history --keychain-profile $NOTARY_PROFILE" >&2
    fi
    id=$(/usr/libexec/PlistBuddy -c 'Print :id' "$result" 2>/dev/null || true)
    status=$(/usr/libexec/PlistBuddy -c 'Print :status' "$result" 2>/dev/null || true)
    if [ "$status" != "Accepted" ]; then
        echo "error: notarization of $(basename "$file") ended with status: ${status:-unknown}" >&2
        if [ -n "$id" ]; then
            echo "The notary log:" >&2
            xcrun notarytool log "$id" --keychain-profile "$NOTARY_PROFILE" >&2 || true
        fi
        exit 1
    fi
    echo "Accepted (submission $id)."
}

step "Notarizing the app"
ZIP="$OUT/$RELEASE_NAME.zip"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"
notarize "$ZIP"
rm -f "$ZIP"
xcrun stapler staple "$APP"
xcrun stapler validate "$APP"

# MARK: The DMG

step "Making the DMG"
DMG="$OUT/$RELEASE_NAME.dmg"
STAGING="$OUT/dmg"
mkdir -p "$STAGING"
ditto "$APP" "$STAGING/$APP_NAME"
ln -s /Applications "$STAGING/Applications"
hdiutil create -quiet -volname "$RELEASE_NAME" -srcfolder "$STAGING" -fs HFS+ -format UDZO -ov "$DMG"
rm -rf "$STAGING"
codesign --force --sign "$IDENTITY_HASH" --timestamp "$DMG"
codesign --verify --strict --verbose=2 "$DMG"

step "Notarizing the DMG"
notarize "$DMG"
xcrun stapler staple "$DMG"
xcrun stapler validate "$DMG"

# MARK: Gatekeeper

step "Checking with Gatekeeper"
spctl -a -vv -t execute "$APP"
spctl -a -vv -t open --context context:primary-signature "$DMG"

step "Done"
echo "App: $APP"
echo "DMG: $DMG"
