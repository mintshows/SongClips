#!/bin/bash
# Builds the iPhone app (SongClipsPhone) and installs it on your own iPhone (#215). The app is a
# personal build: it is not on the App Store.
#
#   sh tools/install-phone.sh            build with Release, install, and open the app
#   sh tools/install-phone.sh --no-open  build and install only
#
# One-time setup:
#   1. Sign in to Xcode › Settings › Accounts with the Apple ID of your developer team.
#   2. On the iPhone: Settings › Privacy & Security › Developer Mode (it shows after the iPhone
#      is connected to the Mac with a cable one time).
#   3. Connect the iPhone and unlock it. Tap Trust if it asks.
#
# The script finds the team ID in the name of the Developer ID Application identity in the
# keychain, as tools/release.sh does. Nothing personal is in this file. Optional settings:
#
#   SONGCLIPS_TEAM_ID    the team ID, when no identity name has it
#   SONGCLIPS_PHONE_ID   the UDID of the iPhone, when more than one iPhone is paired
#
# With a paid team, the signature lasts one year. With a free team, it lasts 7 days. Run the
# script again to install a new build. The library on the iPhone stays.
if [ -z "${BASH_VERSION:-}" ] || shopt -oq posix; then exec /bin/bash "$0" "$@"; fi  # for sh tools/install-phone.sh
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
DERIVED="$ROOT/build/phone"
OPEN=yes

for arg in "$@"; do
    case "$arg" in
        --no-open) OPEN=no ;;
        -h|--help) awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 { exit }' "$0"; exit 0 ;;
        *) echo "error: unknown option: $arg (see --help)" >&2; exit 2 ;;
    esac
done

step() { printf '\n==> %s\n' "$*"; }
fail() { echo "error: $*" >&2; exit 1; }
# Shows the end of an ID, so that logs people paste into issues do not show the whole ID.
masked() { printf '…%s' "${1: -4}"; }

mkdir -p "$ROOT/build"

step "Team"
TEAM_ID=${SONGCLIPS_TEAM_ID:-$(security find-identity -v -p codesigning \
    | sed -n 's/.*"Developer ID Application: .*(\([A-Z0-9]\{10\}\))"$/\1/p' | head -1)}
[ -n "$TEAM_ID" ] || fail "No team ID. Set SONGCLIPS_TEAM_ID to the ID of your developer team."
echo "Team $(masked "$TEAM_ID")"

step "iPhone"
if [ -n "${SONGCLIPS_PHONE_ID:-}" ]; then
    PHONE_ID=$SONGCLIPS_PHONE_ID
else
    # The physical iPhones that are paired with this Mac.
    PHONES=$(xcrun devicectl list devices 2>/dev/null \
        | awk '/physical/ && /iPhone/ { for (i = 1; i <= NF; i++) if ($i ~ /^[0-9A-F]{8}-[0-9A-F]{16}$/) print $i }')
    COUNT=$(printf '%s' "$PHONES" | grep -c . || true)
    [ "$COUNT" -ge 1 ] || fail "No paired iPhone. Connect the iPhone with a cable, unlock it and tap Trust."
    [ "$COUNT" -eq 1 ] || fail "$COUNT iPhones are paired. Set SONGCLIPS_PHONE_ID to the UDID of one (xcrun devicectl list devices)."
    PHONE_ID=$PHONES
fi
echo "iPhone $(masked "$PHONE_ID")"
DETAILS=$(xcrun devicectl device info details --device "$PHONE_ID" 2>&1 || true)
printf '%s\n' "$DETAILS" | grep -q "Developer Mode Status: Enabled" \
    || fail "Developer Mode is off, or the iPhone is not reachable. Turn on Settings › Privacy & Security › Developer Mode, and unlock the iPhone."

step "Build (Release)"
# Building for the iPhone itself registers it on the team, so the profile includes it.
cd "$ROOT/app"
if ! xcodebuild -project SongClips.xcodeproj -scheme SongClipsPhone -configuration Release \
        -destination "id=$PHONE_ID" -derivedDataPath "$DERIVED" \
        -allowProvisioningUpdates -allowProvisioningDeviceRegistration \
        DEVELOPMENT_TEAM="$TEAM_ID" CODE_SIGN_STYLE=Automatic build >"$DERIVED.log" 2>&1; then
    grep -v '^    export' "$DERIVED.log" | grep -E 'error:' | sed "s/$TEAM_ID/<team>/g" | head -20 >&2
    fail "The build failed. The full log is $DERIVED.log."
fi
APP="$DERIVED/Build/Products/Release-iphoneos/SongClipsPhone.app"
[ -d "$APP" ] || fail "The build made no app."

step "Install"
xcrun devicectl device install app --device "$PHONE_ID" "$APP" >"$DERIVED-install.log" 2>&1 || {
    grep -E 'Reason|Suggestion' "$DERIVED-install.log" >&2 || true
    fail "The install failed. Unlock the iPhone and try again. The log is $DERIVED-install.log."
}
echo "Installed."

if [ "$OPEN" = yes ]; then
    step "Open"
    xcrun devicectl device process launch --device "$PHONE_ID" io.github.mintshows.SongClipsPhone >/dev/null 2>&1 \
        && echo "Song Clips is open on the iPhone." \
        || echo "Open Song Clips on the iPhone. If iOS asks, trust the developer in Settings › General › VPN & Device Management."
fi
