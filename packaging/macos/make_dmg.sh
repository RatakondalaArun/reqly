#!/usr/bin/env bash
# Packages the macOS release build as a drag-to-Applications disk image.
#
#   packaging/macos/make_dmg.sh <version> [out-dir]
#
# Run from the repository root after `flutter build macos --release`, and
# after signing if the app is to be signed. The image itself is signed and
# notarised by the release workflow when its secrets are set.
set -euo pipefail

version="${1:?usage: make_dmg.sh <version> [out-dir]}"
out="${2:-dist}"
app="apps/reqly_app/build/macos/Build/Products/Release/Reqly.app"

[[ -d "$app" ]] || { echo "No release build at $app (run flutter build macos --release)" >&2; exit 1; }
mkdir -p "$out"
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT

cp -R "$app" "$stage/"
ln -s /Applications "$stage/Applications"
dmg="$out/Reqly-$version-macos.dmg"
rm -f "$dmg"
hdiutil create -volname "Reqly $version" -srcfolder "$stage" -fs HFS+ -format UDZO -ov "$dmg" >/dev/null
hdiutil verify "$dmg" >/dev/null
echo "$dmg"
