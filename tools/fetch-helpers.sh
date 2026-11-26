#!/bin/sh
# Downloads the command-line tools that the macOS app bundles, into app/Helpers/:
#
#   yt-dlp   finds and downloads the YouTube audio (official macOS build, Unlicense)
#   deno     the JavaScript runtime that yt-dlp needs for YouTube (MIT)
#
# The versions and the SHA-256 sums are fixed here. They come from the official release
# pages. A file with a different sum stops the script. The build phase "Copy helper tools"
# copies the files into SongClips.app/Contents/Helpers/. app/Helpers/ is not in git.
#
# In the app, yt-dlp updates itself in Application Support, so this version is only the
# first one. To change a version, change the number and the sum, then run the script again.
#
#   sh tools/fetch-helpers.sh
set -eu

YTDLP_VERSION=2026.11.23
YTDLP_SHA256=57654854886d0398a798895aadf5173e2749fbb5e249b9f3728022ab376e11fb
DENO_VERSION=2.9.8
DENO_AARCH64_SHA256=9f0bf660393da2eaff044cdc7444cb08c73f235849b61d224d825a194ce7c98e
DENO_X86_64_SHA256=4b2f5edd2639b7470f034238b321d7002d8dfb4726d8558f52c17afac370eb2c

ROOT=$(cd "$(dirname "$0")/.." && pwd)
DEST="$ROOT/app/Helpers"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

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

fetch "https://github.com/yt-dlp/yt-dlp/releases/download/$YTDLP_VERSION/yt-dlp_macos" "$WORK/yt-dlp"
check "$WORK/yt-dlp" "$YTDLP_SHA256"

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

mkdir -p "$WORK/licenses"
fetch "https://raw.githubusercontent.com/yt-dlp/yt-dlp/$YTDLP_VERSION/LICENSE" "$WORK/licenses/yt-dlp LICENSE.txt"
fetch "https://raw.githubusercontent.com/yt-dlp/yt-dlp/$YTDLP_VERSION/THIRD_PARTY_LICENSES.txt" "$WORK/licenses/yt-dlp THIRD_PARTY_LICENSES.txt"
fetch "https://raw.githubusercontent.com/denoland/deno/v$DENO_VERSION/LICENSE.md" "$WORK/licenses/deno LICENSE.md"

rm -rf "$DEST"
mkdir -p "$DEST"
mv "$WORK/yt-dlp" "$WORK/deno" "$WORK/licenses" "$DEST/"
chmod 755 "$DEST/yt-dlp" "$DEST/deno"
printf 'yt-dlp %s\ndeno %s\n' "$YTDLP_VERSION" "$DENO_VERSION" > "$DEST/versions.txt"
echo "Done: $DEST"
cat "$DEST/versions.txt"
