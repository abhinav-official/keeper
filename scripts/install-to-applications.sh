#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="Keeper.app"
DEST="/Applications/$APP_NAME"
CONFIGURATION="${KEEPER_CONFIGURATION:-Release}"
DERIVED="$ROOT/build"
PRODUCT="$DERIVED/Build/Products/$CONFIGURATION/$APP_NAME"
IDENTITY="${KEEPER_SIGN_IDENTITY:--}"

echo "==> Building $APP_NAME ($CONFIGURATION)"
xcodebuild -project "$ROOT/app/Keeper.xcodeproj" \
  -scheme Keeper \
  -configuration "$CONFIGURATION" \
  -destination 'platform=macOS' \
  -derivedDataPath "$DERIVED" \
  CODE_SIGNING_ALLOWED=NO \
  build >/tmp/keeper-install-build.log

if [ ! -d "$PRODUCT" ]; then
  echo "Build product not found: $PRODUCT" >&2
  exit 1
fi

if [ -d "$DEST" ]; then
  echo "==> Replacing existing $DEST"
fi

TMP_DEST="/Applications/.Keeper.app.tmp.$$"
rm -rf "$TMP_DEST"
ditto "$PRODUCT" "$TMP_DEST"

echo "==> Signing in place ($IDENTITY)"
codesign --force --deep --sign "$IDENTITY" --timestamp=none "$TMP_DEST"

echo "==> Installing to $DEST"
rm -rf "$DEST"
mv "$TMP_DEST" "$DEST"

echo "==> Verifying signature"
codesign --verify --deep --strict --verbose=2 "$DEST"
spctl -a -vv "$DEST" || true

echo "==> Installed: $DEST"
