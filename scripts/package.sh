#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' App/Resources/Info.plist 2>/dev/null || true)"
if [ -z "${VERSION}" ]; then
  VERSION="0.1.0"
fi

LOCK="/Users/3ton/WEB/.grok-four-apps/scripts/with-mac-lock.sh"
DERIVED="$ROOT/.build/DerivedData"
DIST="$ROOT/dist"
APP_NAME="DevSpace"
ARCHIVE_NAME="${APP_NAME}-${VERSION}-macOS.zip"

mkdir -p "$DIST"

"$LOCK" DevSpace xcodegen generate
"$LOCK" DevSpace xcodebuild \
  -project DevSpace.xcodeproj \
  -scheme DevSpace \
  -configuration Release \
  -destination 'platform=macOS' \
  -derivedDataPath "$DERIVED" \
  build

APP_PATH="$DERIVED/Build/Products/Release/${APP_NAME}.app"
if [ ! -d "$APP_PATH" ]; then
  echo "Release app not found at $APP_PATH" >&2
  exit 1
fi

BUNDLE_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP_PATH/Contents/Info.plist")"
SHORT_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP_PATH/Contents/Info.plist")"
BUILD="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$APP_PATH/Contents/Info.plist")"
ARCH="$(lipo -archs "$APP_PATH/Contents/MacOS/${APP_NAME}")"

if [ "$BUNDLE_ID" != "com.3tonua.devspace" ]; then
  echo "Unexpected bundle id: $BUNDLE_ID" >&2
  exit 1
fi

STAGE="$DIST/stage"
rm -rf "$STAGE"
mkdir -p "$STAGE"
cp -R "$APP_PATH" "$STAGE/"
(
  cd "$STAGE"
  rm -f "$DIST/$ARCHIVE_NAME"
  ditto -c -k --keepParent "${APP_NAME}.app" "$DIST/$ARCHIVE_NAME"
)
rm -rf "$STAGE"

(
  cd "$DIST"
  shasum -a 256 "$ARCHIVE_NAME" | tee "${ARCHIVE_NAME}.sha256"
)

echo "bundle_id=$BUNDLE_ID"
echo "version=$SHORT_VERSION"
echo "build=$BUILD"
echo "arch=$ARCH"
echo "signing=ad-hoc"
echo "zip=$DIST/$ARCHIVE_NAME"
echo "Ad hoc signing is not a public installable build."
