#!/bin/sh
# Downloads the Python that the iPhone app embeds, into app/PhonePython/:
#
#   Python.xcframework   the official Python for iOS, from python.org (PSF license)
#   app_packages/        pure-Python packages from PyPI:
#     yt_dlp             finds and downloads the YouTube audio (Unlicense)
#     yt_dlp_ejs         the scripts that solve the YouTube challenges (Unlicense, MIT and ISC)
#     certifi            the web certificates, because iOS gives Python no certificate file (MPL-2.0)
#
# All versions are fixed, and the script checks the SHA-256 sum of each download. To use a
# newer yt-dlp, change YTDLP_VERSION and YTDLP_SHA256 (from https://pypi.org/project/yt-dlp/#files).
# The yt-dlp-ejs version must match the version that yt-dlp expects (yt_dlp/extractor/youtube/
# jsc/_builtin/vendor/_info.py).
#
# The build phase "Install Python" of the iPhone target runs this script when the folder is
# missing or out of date. app/PhonePython/ is not in git.
#
#   sh tools/fetch-ios-python.sh
set -eu

PYTHON_VERSION=3.15.3
PYTHON_SHA256=0b397be1701f9a82169a0105fb726ec094b42cf0c8e8e53a0a23eb459481278e
YTDLP_VERSION=2026.12.12
YTDLP_SHA256=76b13e5485f34841bf10807be1103bb9d8e0551c0aef9aedbfd0e8eb69d9d974
EJS_VERSION=0.9.0
EJS_SHA256=26645e3c6ef8cf9fe1ecd99fbbc56c4e2571ee00d0e405bf042b8ceeed55659b
CERTIFI_VERSION=2026.11.20
CERTIFI_SHA256=7422df25243767b9877031a2248cb14d09ddac9beee846f4cef3d5c9191d488f

ROOT=$(cd "$(dirname "$0")/.." && pwd)
DEST="$ROOT/app/PhonePython"
STAMP="python $PYTHON_VERSION, yt-dlp $YTDLP_VERSION, yt-dlp-ejs $EJS_VERSION, certifi $CERTIFI_VERSION"

if [ -f "$DEST/versions.txt" ] && [ "$(cat "$DEST/versions.txt")" = "$STAMP" ]; then
    echo "app/PhonePython is up to date ($STAMP)."
    exit 0
fi

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

fetch() {  # fetch URL FILE SHA256
    echo "Downloading $1"
    curl --fail --silent --show-error --location --retry 2 --output "$2" "$1"
    if ! echo "$3  $2" | shasum -a 256 -c - >/dev/null 2>&1; then
        echo "error: the SHA-256 sum of $(basename "$2") is not $3" >&2
        exit 1
    fi
}

wheel() {  # wheel NAME VERSION SHA256: the pure-Python wheel from PyPI, unpacked into app_packages
    file="$1-$2-py3-none-any.whl"
    fetch "https://files.pythonhosted.org/packages/py3/$(printf %.1s "$1")/$1/$file" "$WORK/$file" "$3"
    unzip -q -o "$WORK/$file" -d "$WORK/app_packages"
}

fetch "https://www.python.org/ftp/python/$PYTHON_VERSION/python-$PYTHON_VERSION-iOS-XCframework.tar.gz" \
    "$WORK/python.tar.gz" "$PYTHON_SHA256"
mkdir -p "$WORK/python"
tar -xzf "$WORK/python.tar.gz" -C "$WORK/python"

mkdir -p "$WORK/app_packages"
wheel yt_dlp "$YTDLP_VERSION" "$YTDLP_SHA256"
wheel yt_dlp_ejs "$EJS_VERSION" "$EJS_SHA256"
wheel certifi "$CERTIFI_VERSION" "$CERTIFI_SHA256"
# The app does not need the command-line launchers or the extra data (manual pages, shell completions).
rm -rf "$WORK/app_packages/bin" "$WORK/app_packages"/*.data

rm -rf "$DEST"
mkdir -p "$DEST"
mv "$WORK/python/Python.xcframework" "$DEST/Python.xcframework"
mv "$WORK/app_packages" "$DEST/app_packages"
echo "$STAMP" > "$DEST/versions.txt"
echo "Installed $STAMP into app/PhonePython."
