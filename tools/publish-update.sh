#!/bin/bash
# Publishes the release in build/release/ as an update (#176): a GitHub release with the DMG, and
# a new version in the Sparkle feed on the gh-pages branch. Run tools/release.sh first.
#
#   sh tools/publish-update.sh --notes notes.md             publish
#   sh tools/publish-update.sh --notes notes.md --dry-run   do every step on this Mac only
#
# The script:
#   1. reads the version, the build number and the stage of build/release/Song Clips.app;
#   2. checks that the DMG is notarized and stapled, and that the build number is higher than
#      every build in the feed;
#   3. signs the DMG with the Sparkle EdDSA key in the login keychain (sign_update);
#   4. makes the GitHub release, for example v1.0-beta.2, with the DMG (a pre-release when the
#      app has a stage);
#   5. adds the version to appcast.xml on the gh-pages branch and pushes it.
#
# The notes file is Markdown. It is the text of the GitHub release and of the update window.
# Nothing personal is in this file. RELEASING.md has the one-time setup.
if [ -z "${BASH_VERSION:-}" ] || shopt -oq posix; then exec /bin/bash "$0" "$@"; fi
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
OUT="$ROOT/build/release"
REPO="mintshows/SongClips"
FEED_URL="https://mintshows.github.io/SongClips/appcast.xml"
NOTES=""
DRY_RUN=no

while [ $# -gt 0 ]; do
    case "$1" in
        --notes) NOTES=${2:-}; shift 2 ;;
        --dry-run) DRY_RUN=yes; shift ;;
        -h|--help) awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 { exit }' "$0"; exit 0 ;;
        *) echo "error: unknown option: $1 (see --help)" >&2; exit 2 ;;
    esac
done

step() { printf '\n==> %s\n' "$*"; }
fail() { echo "error: $*" >&2; exit 1; }

[ -n "$NOTES" ] || fail "Give the release notes: --notes notes.md"
[ -f "$NOTES" ] || fail "The notes file does not exist: $NOTES"

# MARK: The release

step "Reading the release in build/release"
shopt -s nullglob
APPS=("$OUT"/*.app)
DMGS=("$OUT"/*.dmg)
shopt -u nullglob
[ "${#APPS[@]}" -eq 1 ] || fail "Expected one app in $OUT. Run tools/release.sh first."
[ "${#DMGS[@]}" -eq 1 ] || fail "Expected one DMG in $OUT. Run tools/release.sh without --no-notarize first."
APP=${APPS[0]}
DMG=${DMGS[0]}
PLIST="$APP/Contents/Info.plist"
plist_value() { /usr/libexec/PlistBuddy -c "Print :$1" "$PLIST" 2>/dev/null || true; }
VERSION=$(plist_value CFBundleShortVersionString)
BUILD=$(plist_value CFBundleVersion)
STAGE=$(plist_value SCReleaseStage)
FEED_IN_APP=$(plist_value SUFeedURL)
[ -n "$VERSION" ] && [ -n "$BUILD" ] || fail "The app has no version or build number."
[[ "$BUILD" =~ ^[0-9]+$ ]] || fail "The build number must be a whole number: $BUILD"
[ "$FEED_IN_APP" = "$FEED_URL" ] || fail "The app has SUFeedURL '$FEED_IN_APP', not $FEED_URL."
[ -n "$(plist_value SUPublicEDKey)" ] || fail "The app has no SUPublicEDKey."

# The tag comes from the version and the stage: "Beta 2" gives v1.0-beta.2, and no stage
# gives v1.0. Each release needs a new stage label, for example "Beta 3" or "RC 1".
if [ -n "$STAGE" ]; then
    SLUG=$(printf '%s' "$STAGE" | tr '[:upper:]' '[:lower:]' | tr -s ' ' '.')
    [[ "$SLUG" =~ ^[a-z0-9.]+$ ]] || fail "Use only letters, numbers and spaces in SCReleaseStage: $STAGE"
    TAG="v$VERSION-$SLUG"
    ASSET="Song-Clips-$VERSION-$SLUG.dmg"
    PRERELEASE=(--prerelease)
else
    TAG="v$VERSION"
    ASSET="Song-Clips-$VERSION.dmg"
    PRERELEASE=()
fi
TITLE="Song Clips $VERSION${STAGE:+ $STAGE}"
if gh release view "$TAG" --repo "$REPO" >/dev/null 2>&1; then
    fail "The release $TAG exists. Change SCReleaseStage (for example to the next beta) and raise the build number."
fi
URL="https://github.com/$REPO/releases/download/$TAG/$ASSET"
echo "$TITLE: tag $TAG, file $ASSET"

step "Checking the DMG"
xcrun stapler validate "$DMG" >/dev/null || fail "The DMG has no notarization ticket. Run tools/release.sh without --no-notarize."
spctl -a -t open --context context:primary-signature "$DMG" 2>/dev/null || fail "Gatekeeper refuses the DMG."
echo "The DMG is notarized and stapled."

# MARK: The feed

WORK=$(mktemp -d)
# The new branch of a first feed is only local and temporary: the push goes to gh-pages.
NEW_LOCAL=gh-pages-new
trap 'git -C "$ROOT" worktree remove --force "$WORK/pages" >/dev/null 2>&1 || true; git -C "$ROOT" branch -D "$NEW_LOCAL" >/dev/null 2>&1 || true; rm -rf "$WORK"' EXIT

step "Getting the feed from the gh-pages branch"
if git -C "$ROOT" fetch --quiet origin gh-pages 2>/dev/null; then
    git -C "$ROOT" worktree add --quiet --detach "$WORK/pages" FETCH_HEAD
    NEW_BRANCH=no
else
    echo "The gh-pages branch does not exist yet. The script makes it."
    git -C "$ROOT" branch -D "$NEW_LOCAL" >/dev/null 2>&1 || true  # from a run that stopped
    git -C "$ROOT" worktree add --quiet --detach "$WORK/pages" HEAD
    git -C "$WORK/pages" checkout --quiet --orphan "$NEW_LOCAL"
    git -C "$WORK/pages" rm -rf --quiet .
    python3 -I "$ROOT/tools/appcast.py" new "$WORK/pages/appcast.xml"
    touch "$WORK/pages/.nojekyll"
    printf '<!doctype html><meta charset="utf-8"><title>Song Clips updates</title>\n<p>This site has the update feed of <a href="https://github.com/%s">Song Clips</a>: <a href="appcast.xml">appcast.xml</a>.</p>\n' "$REPO" > "$WORK/pages/index.html"
    NEW_BRANCH=yes
fi
LATEST=$(python3 -I "$ROOT/tools/appcast.py" latest "$WORK/pages/appcast.xml")
[ "$BUILD" -gt "$LATEST" ] || fail "Build $BUILD is not higher than build $LATEST in the feed. Raise CURRENT_PROJECT_VERSION in Xcode, then run tools/release.sh again."
echo "Build $BUILD is higher than build $LATEST in the feed."

step "Signing the DMG for Sparkle"
SIGN_UPDATE=$(find "$OUT/DerivedData/SourcePackages/artifacts" -path '*/Sparkle/bin/sign_update' -type f 2>/dev/null | head -1)
[ -x "$SIGN_UPDATE" ] || fail "sign_update is missing. tools/release.sh downloads Sparkle into build/release/DerivedData."
cp "$DMG" "$WORK/$ASSET"
# Prints: sparkle:edSignature="…" length="…". The private key stays in the keychain.
SIGNED=$("$SIGN_UPDATE" "$WORK/$ASSET")
SIGNATURE=$(printf '%s' "$SIGNED" | sed -n 's/.*sparkle:edSignature="\([^"]*\)".*/\1/p')
LENGTH=$(printf '%s' "$SIGNED" | sed -n 's/.*length="\([0-9]*\)".*/\1/p')
[ -n "$SIGNATURE" ] && [ -n "$LENGTH" ] || fail "sign_update did not sign the DMG. Is the Sparkle key in the keychain? (RELEASING.md)"
echo "Signed: $LENGTH bytes."

python3 -I "$ROOT/tools/appcast.py" add "$WORK/pages/appcast.xml" --build "$BUILD" --version "$VERSION" \
    --stage "$STAGE" --url "$URL" --length "$LENGTH" --signature "$SIGNATURE" --notes "$NOTES"
git -C "$WORK/pages" add -A
git -C "$WORK/pages" commit --quiet -m "Feed: $TITLE"

if [ "$DRY_RUN" = yes ]; then
    step "Dry run: nothing was published"
    cp "$WORK/pages/appcast.xml" "$OUT/appcast-dry-run.xml"
    echo "The new feed is in $OUT/appcast-dry-run.xml."
    echo "Without --dry-run, the script makes the release $TAG and pushes the feed to gh-pages."
    exit 0
fi

# MARK: Publish

step "Making the GitHub release $TAG"
gh release create "$TAG" "$WORK/$ASSET#$TITLE (DMG)" --repo "$REPO" --target "$(git -C "$ROOT" rev-parse HEAD)" \
    --title "$TITLE" --notes-file "$NOTES" "${PRERELEASE[@]}"

step "Pushing the feed to gh-pages"
git -C "$WORK/pages" push --quiet origin HEAD:refs/heads/gh-pages
[ "$NEW_BRANCH" = no ] || echo "The gh-pages branch is new. Turn on GitHub Pages for it: Settings > Pages > Branch: gh-pages."

step "Done"
echo "Release: https://github.com/$REPO/releases/tag/$TAG"
echo "Feed: $FEED_URL (GitHub Pages can take a few minutes)"
