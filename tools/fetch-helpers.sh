#!/bin/sh
# Downloads the command-line tools that the macOS app bundles, into app/Helpers/:
#
#   yt-dlp   finds and downloads the YouTube audio (official macOS build, Unlicense)
#   deno     the JavaScript runtime that yt-dlp needs for YouTube (MIT)
#
# yt-dlp is the latest stable release, because YouTube changes often. The script checks the
# file against SHA2-256SUMS of the same release. When gpg is installed, it also checks the
# signature of SHA2-256SUMS with the yt-dlp signing key in tools/yt-dlp-signing-key.asc.
# deno has a fixed version and a fixed SHA-256 sum, because yt-dlp is tested with it.
#
# The build phase "Copy helper tools" runs this script, then copies the files into
# Song Clips.app/Contents/Helpers/. app/Helpers/ is not in git.
#
#   sh tools/fetch-helpers.sh            yt-dlp and deno
#   sh tools/fetch-helpers.sh --yt-dlp   only a newer yt-dlp, when there is one
#
# YTDLP_VERSION=2026.11.23 sh tools/fetch-helpers.sh uses that yt-dlp version in place of the latest.
set -eu

DENO_VERSION=2.9.8
DENO_AARCH64_SHA256=9f0bf660393da2eaff044cdc7444cb08c73f235849b61d224d825a194ce7c98e
DENO_X86_64_SHA256=4b2f5edd2639b7470f034238b321d7002d8dfb4726d8558f52c17afac370eb2c
# The fingerprint of the yt-dlp signing key (tools/yt-dlp-signing-key.asc).
YTDLP_KEY_FINGERPRINT=AC0CBBE6848D6A873464AF4E57CF65933B5A7581

ROOT=$(cd "$(dirname "$0")/.." && pwd)
DEST="$ROOT/app/Helpers"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
ONLY_YTDLP=no
[ "${1:-}" = "--yt-dlp" ] && ONLY_YTDLP=yes

fetch() {  # fetch URL FILE
    echo "Downloading $1"
    curl --fail --silent --show-error --location --retry 2 --output "$2" "$1"
}

check() {  # check FILE SHA256
    if ! echo "$2  $1" | shasum -a 256 -c - >/dev/null 2>&1; then
        echo "error: the SHA-256 sum of $(basename "$1") is not $2" >&2
        exit 1
    fi
}

installed_version() {  # installed_version TOOL
    [ -f "$DEST/versions.txt" ] && sed -n "s/^$1 //p" "$DEST/versions.txt" || true
}

mkdir -p "$DEST/licenses"

# yt-dlp: the latest stable release, from the address that releases/latest goes to.
if [ -z "${YTDLP_VERSION:-}" ]; then
    LATEST=$(curl --fail --silent --show-error --location --head --output /dev/null \
        --write-out '%{url_effective}' https://github.com/yt-dlp/yt-dlp/releases/latest)
    YTDLP_VERSION=${LATEST##*/}
fi
case "$YTDLP_VERSION" in
    20[0-9][0-9].[0-9]*) ;;
    *) echo "error: unexpected yt-dlp version: $YTDLP_VERSION" >&2; exit 1 ;;
esac

if [ -x "$DEST/yt-dlp" ] && [ "$(installed_version yt-dlp)" = "$YTDLP_VERSION" ]; then
    echo "yt-dlp $YTDLP_VERSION is up to date"
else
    BASE="https://github.com/yt-dlp/yt-dlp/releases/download/$YTDLP_VERSION"
    fetch "$BASE/SHA2-256SUMS" "$WORK/SHA2-256SUMS"
    if command -v gpg >/dev/null 2>&1; then
        fetch "$BASE/SHA2-256SUMS.sig" "$WORK/SHA2-256SUMS.sig"
        mkdir -m 700 "$WORK/gpg"
        gpg --homedir "$WORK/gpg" --batch --quiet --import "$ROOT/tools/yt-dlp-signing-key.asc" 2>/dev/null
        if ! gpg --homedir "$WORK/gpg" --batch --status-fd 1 --verify "$WORK/SHA2-256SUMS.sig" "$WORK/SHA2-256SUMS" 2>/dev/null \
            | grep -q "VALIDSIG $YTDLP_KEY_FINGERPRINT "; then
            echo "error: the signature of SHA2-256SUMS of yt-dlp $YTDLP_VERSION is not valid" >&2
            exit 1
        fi
        echo "The signature of the yt-dlp sums is valid"
    else
        echo "warning: gpg is not installed, so the signature of the yt-dlp sums is not checked"
    fi
    YTDLP_SHA256=$(awk '$2 == "yt-dlp_macos" { print $1 }' "$WORK/SHA2-256SUMS")
    [ -n "$YTDLP_SHA256" ] || { echo "error: SHA2-256SUMS has no yt-dlp_macos" >&2; exit 1; }
    fetch "$BASE/yt-dlp_macos" "$WORK/yt-dlp"
    check "$WORK/yt-dlp" "$YTDLP_SHA256"
    fetch "https://raw.githubusercontent.com/yt-dlp/yt-dlp/$YTDLP_VERSION/LICENSE" "$WORK/yt-dlp LICENSE.txt"
    fetch "https://raw.githubusercontent.com/yt-dlp/yt-dlp/$YTDLP_VERSION/THIRD_PARTY_LICENSES.txt" "$WORK/yt-dlp THIRD_PARTY_LICENSES.txt"
    chmod 755 "$WORK/yt-dlp"
    mv -f "$WORK/yt-dlp" "$DEST/yt-dlp"
    mv -f "$WORK/yt-dlp LICENSE.txt" "$WORK/yt-dlp THIRD_PARTY_LICENSES.txt" "$DEST/licenses/"
fi
touch "$DEST/.yt-dlp-checked"

# deno: the fixed version.
if [ "$ONLY_YTDLP" = no ] && { [ ! -x "$DEST/deno" ] || [ "$(installed_version deno)" != "$DENO_VERSION" ]; }; then
    for arch in aarch64 x86_64; do
        fetch "https://github.com/denoland/deno/releases/download/v$DENO_VERSION/deno-$arch-apple-darwin.zip" "$WORK/deno-$arch.zip"
    done
    check "$WORK/deno-aarch64.zip" "$DENO_AARCH64_SHA256"
    check "$WORK/deno-x86_64.zip" "$DENO_X86_64_SHA256"
    for arch in aarch64 x86_64; do
        mkdir "$WORK/deno-$arch"
        unzip -q "$WORK/deno-$arch.zip" -d "$WORK/deno-$arch"
    done
    # One file for both Mac types. The build phase keeps only the types of the build.
    lipo -create "$WORK/deno-aarch64/deno" "$WORK/deno-x86_64/deno" -output "$WORK/deno"
    fetch "https://raw.githubusercontent.com/denoland/deno/v$DENO_VERSION/LICENSE.md" "$DEST/licenses/deno LICENSE.md"
    chmod 755 "$WORK/deno"
    mv -f "$WORK/deno" "$DEST/deno"
else
    DENO_VERSION=$(installed_version deno)
fi

printf 'yt-dlp %s\ndeno %s\n' "$YTDLP_VERSION" "$DENO_VERSION" > "$DEST/versions.txt"
cat "$DEST/versions.txt"
