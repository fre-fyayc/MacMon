#!/bin/zsh
# Builds a release of MacMon to share: one app for Apple silicon and Intel,
# zipped for a GitHub release.
# Usage: tools/package.sh 1.0.0      writes dist/MacMon-1.0.0.zip
#
# Signing: with a "Developer ID Application" certificate in the keychain
# (SIGN_IDENTITY="Developer ID Application: …"), the app is signed with it
# and can be notarized. Without one it is signed ad hoc, and people open it
# the first time through System Settings > Privacy & Security > Open Anyway
# (see README.md).
set -euo pipefail
here=${0:A:h:h}
name="MacMon"
version="${1:?usage: tools/package.sh <version, like 1.0.0>}"
scratch="$HOME/Library/Developer/$name/release-build"
dist="$here/dist"
identity="${SIGN_IDENTITY:--}"

echo "building $name $version for arm64 and x86_64…"
# Intel Macs run macOS 26 at most, the oldest MacMon supports; keep them in.
# The toolchain's "x86_64 is deprecated" warning is expected.
flags=(-c release --arch arm64 --arch x86_64 --package-path "$here" --scratch-path "$scratch")
swift build $flags 2>&1 | grep -E "error|warning:" | grep -v "x86_64 architecture is deprecated" || true
bin="$(swift build $flags --show-bin-path)/$name"
[[ -x "$bin" ]] || { echo "build failed"; exit 1; }
lipo -archs "$bin"

rm -rf "$dist" && mkdir -p "$dist"
app="$dist/$name.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin" "$app/Contents/MacOS/$name"
sed -e "s/__BUILD__/$(date +%Y%m%d%H%M)/" "$here/Info.plist.in" > "$app/Contents/Info.plist"
plutil -replace CFBundleShortVersionString -string "$version" "$app/Contents/Info.plist"
"$here/tools/make_icon.sh" > /dev/null
cp -X "$here/Resources/Assets.car" "$here/Resources/AppIcon.icns" "$app/Contents/Resources/"
xattr -cr "$app"
if [[ "$identity" == "-" ]]; then
  codesign --force --sign - "$app"
else
  codesign --force --options runtime --timestamp --sign "$identity" "$app"
fi
codesign --verify --strict "$app" && echo "signed: $identity"

zip="$dist/$name-$version.zip"
# ditto keeps the bundle exactly as Finder would zip it.
ditto -c -k --keepParent "$app" "$zip"
shasum -a 256 "$zip" | tee "$zip.sha256"
echo "wrote $zip"
