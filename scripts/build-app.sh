#!/bin/bash
# Usage: scripts/build-app.sh [debug|release]
set -euo pipefail

config="${1:-debug}"
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
app="$root/build/MacTweaks.app"
identity="MacTweaks Dev"

case "$config" in
	debug | release) ;;
	*) echo "Usage: $0 [debug|release]" >&2; exit 64 ;;
esac

swift build --package-path "$root" -c "$config" --product MacTweaks
bin="$(swift build --package-path "$root" -c "$config" --show-bin-path)"

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin/MacTweaks" "$app/Contents/MacOS/MacTweaks"

# SwiftPM records the deployment target as the SDK version, and macOS then draws the app in its old look.
sdk="$(xcrun --show-sdk-version)"
exe="$app/Contents/MacOS/MacTweaks"
xcrun vtool -set-build-version macos 14.0 "$sdk" -replace -output "$exe.new" "$exe"
chmod +x "$exe.new"
mv "$exe.new" "$exe"
marked="$(xcrun vtool -show-build "$exe" | awk '$1 == "sdk" { print $2 }' | sort -u)"
[[ "$marked" == "$sdk" ]] || { echo "The binary says SDK $marked instead of $sdk." >&2; exit 1; }

cp "$root/Resources/Info.plist" "$app/Contents/Info.plist"
cp "$root/Resources/AppIcon.icns" "$app/Contents/Resources/AppIcon.icns"

# Runs inside /usr/bin/perl, which is arm64e on Apple silicon.
helper="$app/Contents/Frameworks/PlaybackHelper.dylib"
mkdir -p "$app/Contents/Frameworks"
xcrun clang -dynamiclib -fobjc-arc -O2 -Wall -Wextra -Wno-unused-parameter -Werror -arch "$(uname -m)" -arch arm64e -mmacosx-version-min=14.0 \
	-framework Foundation -install_name @rpath/PlaybackHelper.dylib -o "$helper" "$root/Sources/PlaybackHelper/PlaybackHelper.m"

# Without -v, because a self-signed certificate is usable but never listed as valid.
# Not grep -q: closing the pipe early would fail under pipefail.
if ! security find-identity -p codesigning | grep -F "\"$identity\"" >/dev/null; then
	echo "No \"$identity\" identity, signing ad hoc. The Accessibility grant is lost on every rebuild."
	identity="-"
fi
codesign --force --sign "$identity" "$helper"
codesign --force --sign "$identity" "$app"

echo "$app"
