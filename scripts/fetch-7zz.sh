#!/bin/bash
# Downloads the official 7-Zip console program for macOS into ./Vendor and
# checks it against a known SHA-256, so the build always uses the exact file
# this project was tested with. Source: https://github.com/ip7z/7zip (official).
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="26.06"
FILE="7z2606-mac.tar.xz"
SHA256="b6f17920b4240940461dac8ef4009891881ac44d2a5ead625ede2ec8472185dd"
URL="https://github.com/ip7z/7zip/releases/download/$VERSION/$FILE"

if [ -x Vendor/7zz ] && [ "$(cat Vendor/7zz.version 2>/dev/null)" = "$VERSION" ]; then
    echo "==> 7-Zip $VERSION already in Vendor/"
    exit 0
fi

mkdir -p Vendor
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "==> Downloading 7-Zip $VERSION"
curl -fL --silent --show-error -o "$TMP/$FILE" "$URL"

echo "==> Checking SHA-256"
ACTUAL="$(shasum -a 256 "$TMP/$FILE" | awk '{print $1}')"
if [ "$ACTUAL" != "$SHA256" ]; then
    echo "error: checksum mismatch for $FILE" >&2
    echo "  expected $SHA256" >&2
    echo "  got      $ACTUAL" >&2
    exit 1
fi

tar -xJf "$TMP/$FILE" -C "$TMP" 7zz License.txt
cp "$TMP/7zz" Vendor/7zz
cp "$TMP/License.txt" Vendor/7-Zip-License.txt
chmod +x Vendor/7zz
echo "$VERSION" > Vendor/7zz.version
echo "==> Vendor/7zz ready"
