#!/bin/bash
# Builds the Apple Silicon zip and Homebrew formula, then makes a draft GitHub release.
#   ./release.sh v0.1.0               build and create the draft release
#   ./release.sh v0.1.0 --build-only  just build, for testing
set -euo pipefail
cd "$(dirname "$0")"

VERSION="${1:-}"
[[ "$VERSION" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "usage: ./release.sh v0.1.0 [--build-only]"; exit 1; }
BUILD_ONLY="${2:-}"

if [ "$BUILD_ONLY" != "--build-only" ]; then
    [ -z "$(git status --porcelain)" ] || { echo "Commit your changes first."; exit 1; }
    git fetch -q origin
    [ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || { echo "Push main first, the release is made from it."; exit 1; }
    if git ls-remote --exit-code --tags origin "refs/tags/$VERSION" >/dev/null; then
        echo "$VERSION already exists."; exit 1
    fi
fi

swift build -c release --arch arm64
BIN="$(swift build -c release --arch arm64 --show-bin-path)/Inlay"

DIST="dist/$VERSION"
STAGE="$DIST/stage"
APP="$STAGE/Inlay.app"
ZIP="$DIST/Inlay-$VERSION-macos-arm64.zip"
rm -rf "$DIST"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp "$BIN" "$APP/Contents/MacOS/Inlay"
cp Resources/Info.plist "$APP/Contents/Info.plist"
plutil -replace CFBundleShortVersionString -string "${VERSION#v}" "$APP/Contents/Info.plist"
plutil -replace CFBundleVersion -string "${VERSION#v}" "$APP/Contents/Info.plist"
cp LICENSE "$APP/Contents/Resources/LICENSE"
cp .build/checkouts/SwiftTerm/LICENSE "$APP/Contents/Resources/LICENSE-SwiftTerm"
# Keeps the zip from holding one folder, which Homebrew would step into and miss Inlay.app.
cp LICENSE "$STAGE/LICENSE"

# Ad-hoc, since a developer certificate would put your name and email in every download.
codesign --force --sign - "$APP"
codesign --verify --strict "$APP"

(cd "$STAGE" && ditto -c -k --norsrc . "../$(basename "$ZIP")")
SHA="$(shasum -a 256 "$ZIP" | awk '{print $1}')"
sed -e "s/__VERSION__/$VERSION/g" -e "s/__VERSION_NUMBER__/${VERSION#v}/" -e "s/__SHA256__/$SHA/" -e '/^# Template/d' packaging/inlay.rb > "$DIST/inlay.rb"

echo "Built $ZIP"
echo "sha256 $SHA"
echo "Formula $DIST/inlay.rb"
[ "$BUILD_ONLY" = "--build-only" ] && exit 0

gh release create "$VERSION" "$ZIP" --draft --target main --title "Inlay $VERSION" --generate-notes
echo "Draft release made. Publish it on GitHub, then copy $DIST/inlay.rb into the tap."
