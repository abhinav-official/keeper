#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$ROOT/docs/design/icon-b.webp.b64"
APPICON="$ROOT/app/Keeper/Assets.xcassets/AppIcon.appiconset"
TMPDIR_SAFE="${TMPDIR:-/tmp}/keeper-icon-build"
mkdir -p "$TMPDIR_SAFE"

if [ ! -f "$SRC" ]; then
  echo "Missing source: $SRC" >&2
  exit 1
fi

MASTER_WEBP="$TMPDIR_SAFE/icon-b.webp"
MASTER_PNG="$TMPDIR_SAFE/icon-b-1024.png"
base64 -D < "$SRC" > "$MASTER_WEBP"
sips -s format png "$MASTER_WEBP" --out "$MASTER_PNG" >/dev/null
sips -z 1024 1024 "$MASTER_PNG" --out "$MASTER_PNG" >/dev/null

mkdir -p "$APPICON"
rm -f "$APPICON"/*.png

# Generate all required mac sizes. Small sizes are downscaled from the same master;
# the glow naturally flattens at 16/32/64px, keeping the eye rings clean.
while read -r name px; do
  sips -z "$px" "$px" "$MASTER_PNG" --out "$APPICON/$name" >/dev/null
done <<'SIZES'
icon_16x16.png 16
icon_16x16@2x.png 32
icon_32x32.png 32
icon_32x32@2x.png 64
icon_128x128.png 128
icon_128x128@2x.png 256
icon_256x256.png 256
icon_256x256@2x.png 512
icon_512x512.png 512
icon_512x512@2x.png 1024
SIZES

cat > "$APPICON/Contents.json" <<'JSON'
{
  "images" : [
    {"filename":"icon_16x16.png","idiom":"mac","scale":"1x","size":"16x16"},
    {"filename":"icon_16x16@2x.png","idiom":"mac","scale":"2x","size":"16x16"},
    {"filename":"icon_32x32.png","idiom":"mac","scale":"1x","size":"32x32"},
    {"filename":"icon_32x32@2x.png","idiom":"mac","scale":"2x","size":"32x32"},
    {"filename":"icon_128x128.png","idiom":"mac","scale":"1x","size":"128x128"},
    {"filename":"icon_128x128@2x.png","idiom":"mac","scale":"2x","size":"128x128"},
    {"filename":"icon_256x256.png","idiom":"mac","scale":"1x","size":"256x256"},
    {"filename":"icon_256x256@2x.png","idiom":"mac","scale":"2x","size":"256x256"},
    {"filename":"icon_512x512.png","idiom":"mac","scale":"1x","size":"512x512"},
    {"filename":"icon_512x512@2x.png","idiom":"mac","scale":"2x","size":"512x512"}
  ],
  "info" : {"author":"xcode","version":1}
}
JSON

echo "Generated Keeper app icon set in $APPICON"
