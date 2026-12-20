#!/bin/bash
# Builds the Apple Silicon zip and Homebrew formulas, makes a draft GitHub release,
# then on your OK publishes it and updates reecepbcups/homebrew-tap.
#   ./release.sh v1.0.1               the whole release
#   ./release.sh v1.0.1 --build-only  just build, for testing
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

# inlay.rb always points at the newest release, so `brew upgrade` moves people to it.
# inlay@X.Y.Z.rb stays on this version for anyone who wants to pin it.
NUMBER="${VERSION#v}"
PINNED="inlay@$NUMBER"
formula() {
    sed -e "s/__CLASS__/$1/" -e "s/__FORMULA__/$2/" -e "s/__VERSION__/$VERSION/g" \
        -e "s/__VERSION_NUMBER__/$NUMBER/" -e "s/__SHA256__/$SHA/" -e '/^# Template/d' packaging/inlay.rb
}
formula Inlay inlay | sed '/# keg_only/d' > "$DIST/inlay.rb"
formula "InlayAT${NUMBER//./}" "$PINNED" | sed 's/# keg_only/keg_only/' > "$DIST/$PINNED.rb"

echo "Built $ZIP"
echo "sha256 $SHA"
echo "Formulas $DIST/inlay.rb $DIST/$PINNED.rb"
[ "$BUILD_ONLY" = "--build-only" ] && exit 0

gh release create "$VERSION" "$ZIP" --draft --target main --title "Inlay $VERSION" --generate-notes
echo
read -r -p "Draft release made. Publish $VERSION and update the Homebrew tap now? [y/N] " answer
[ "$answer" = "y" ] || { echo "Left as a draft. Rerunning will fail on the existing tag, so publish it on GitHub and copy the formulas into the tap yourself."; exit 0; }

gh release edit "$VERSION" --draft=false --latest
# Only after publishing, so inlay.rb never points at a zip that isn't downloadable yet.
TAP="$(mktemp -d)"
gh repo clone reecepbcups/homebrew-tap "$TAP" -- -q
cp "$DIST/inlay.rb" "$DIST/$PINNED.rb" "$TAP/Formula/"
git -C "$TAP" add Formula
git -C "$TAP" commit -q -m "inlay $NUMBER"
git -C "$TAP" push -q
rm -rf "$TAP"
echo "Published $VERSION. brew install reecepbcups/tap/inlay now gets it, and so does brew upgrade."
