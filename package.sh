#!/bin/zsh
set -eu
cd "${0:A:h}"
./build.sh
lipo Hush.app/Contents/MacOS/Hush -verify_arch arm64
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
ditto Hush.app "$stage/Hush.app"
ln -s /Applications "$stage/Applications"
mkdir -p dist
hdiutil create -ov -fs HFS+ -format UDZO -volname Hush -srcfolder "$stage" dist/Hush.dmg
hdiutil verify dist/Hush.dmg
cd dist
shasum -a 256 Hush.dmg > Hush.dmg.sha256
shasum -a 256 -c Hush.dmg.sha256
