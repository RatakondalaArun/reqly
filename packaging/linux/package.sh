#!/usr/bin/env bash
# Packages a Linux release build as .tar.gz, .deb and AppImage.
#
#   packaging/linux/package.sh <version> [out-dir]
#
# Run from the repository root after `flutter build linux --release`.
# Needs dpkg-deb (any Debian or Ubuntu system) and curl for appimagetool.
# REQLY_MAINTAINER and REQLY_HOMEPAGE fill the .deb fields of those names;
# APPIMAGETOOL points at a local appimagetool instead of downloading one.
set -euo pipefail

version="${1:?usage: package.sh <version> [out-dir]}"
out="${2:-dist}"
arch_deb="amd64"
arch_appimage="x86_64"
here="$(cd "$(dirname "$0")" && pwd)"
bundle="apps/reqly_app/build/linux/x64/release/bundle"

[[ -x "$bundle/reqly" ]] || { echo "No release build at $bundle (run flutter build linux --release)" >&2; exit 1; }
mkdir -p "$out"
out="$(cd "$out" && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

# 1. Portable archive: unpack anywhere and run ./reqly.
tar -C "$(dirname "$bundle")" -czf "$out/Reqly-$version-linux-x64.tar.gz" --transform "s/^bundle/reqly-$version/" bundle

# 2. Debian package: the bundle goes to /opt/reqly, with a launcher in /usr/bin.
deb="$work/deb"
mkdir -p "$deb/DEBIAN" "$deb/opt/reqly" "$deb/usr/bin" \
  "$deb/usr/share/applications" "$deb/usr/share/icons/hicolor/256x256/apps"
cp -a "$bundle/." "$deb/opt/reqly/"
ln -s /opt/reqly/reqly "$deb/usr/bin/reqly"
cp "$here/dev.reqly.app.desktop" "$deb/usr/share/applications/"
cp "$here/reqly.png" "$deb/usr/share/icons/hicolor/256x256/apps/dev.reqly.app.png"
size_kb="$(du -sk "$deb" | cut -f1)"
cat > "$deb/DEBIAN/control" <<CONTROL
Package: reqly
Version: $version
Section: devel
Priority: optional
Architecture: $arch_deb
Installed-Size: $size_kb
Depends: libgtk-3-0, libsecret-1-0, libkeybinder-3.0-0
Maintainer: ${REQLY_MAINTAINER:-Reqly maintainers <reqly@localhost>}
${REQLY_HOMEPAGE:+Homepage: $REQLY_HOMEPAGE
}Description: Local-first REST API client
 Send, organise and test HTTP requests. Collections, environments with
 secret variables kept in the system keyring, history, cURL import,
 Postman and OpenAPI import, code generation and a collection runner.
CONTROL
dpkg-deb --root-owner-group --build "$deb" "$out/reqly_${version}_${arch_deb}.deb"

# 3. AppImage: one file that runs on most distributions. libsecret and
# keybinder still come from the system, as with the .deb.
app="$work/Reqly.AppDir"
mkdir -p "$app/usr/bin"
cp -a "$bundle/." "$app/usr/bin/"
cp "$here/dev.reqly.app.desktop" "$app/"
cp "$here/reqly.png" "$app/dev.reqly.app.png"
cat > "$app/AppRun" <<'APPRUN'
#!/bin/sh
here="$(dirname "$(readlink -f "$0")")"
exec "$here/usr/bin/reqly" "$@"
APPRUN
chmod +x "$app/AppRun"
tool="${APPIMAGETOOL:-$work/appimagetool}"
if [[ ! -x "$tool" ]]; then
  curl -fsSL -o "$tool" \
    "https://github.com/AppImage/appimagetool/releases/download/continuous/appimagetool-$arch_appimage.AppImage"
  chmod +x "$tool"
fi
# CI runners have no FUSE: run the tool from its extracted files.
ARCH="$arch_appimage" APPIMAGE_EXTRACT_AND_RUN=1 "$tool" --no-appstream "$app" "$out/Reqly-$version-linux-x86_64.AppImage"

ls -l "$out"
