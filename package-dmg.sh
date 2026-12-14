#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build dist
version=$(plutil -extract CFBundleShortVersionString raw Info.plist)
name="Pulse-$version-universal.dmg"
stage=$(mktemp -d "$PWD/.build/package.XXXXXXXX")
bash build.sh "$stage/Pulse.app"
ln -s /Applications "$stage/Applications"
hdiutil create -volname "Pulse $version" -srcfolder "$stage" -fs HFS+ -format UDZO -ov "dist/$name"
cd dist
hdiutil verify "$name"
shasum -a 256 "$name" > "$name.sha256"
shasum -a 256 -c "$name.sha256"
