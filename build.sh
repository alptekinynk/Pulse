#!/bin/bash
set -eu
cd "$(dirname "$0")"
test -f node_modules/@xterm/xterm/lib/xterm.js || npm ci --ignore-scripts
app="${1:-$PWD/Pulse.app}"
B="$app/Contents"
R="$B/Resources"
mkdir -p "$B/MacOS" "$R" .build
export CLANG_MODULE_CACHE_PATH="$PWD/.build/cache"
cp ui/{app.js,app.css,index.html} "$R/"
cp node_modules/@xterm/{xterm/lib/xterm.js,xterm/css/xterm.css,addon-fit/lib/addon-fit.js} "$R/"
for f in xterm addon-fit; do cp "node_modules/@xterm/$f/LICENSE" "$R/$f-LICENSE.txt"; done
mkdir -p .build/Pulse.iconset
swift -module-cache-path .build/cache icon.swift "$R/Pulse.icns"
cp Info.plist "$B/"
minimum=$(plutil -extract LSMinimumSystemVersion raw Info.plist)
for arch in arm64 x86_64; do
  target="$arch-apple-macosx$minimum"
  clang -target "$target" -Wall -c shell.c -o ".build/shell-$arch.o"
  swiftc -target "$target" -O main.swift Transfer.swift ".build/shell-$arch.o" -import-objc-header shell.h -o ".build/Pulse-$arch"
done
lipo -create .build/Pulse-arm64 .build/Pulse-x86_64 -output "$B/MacOS/Pulse"
codesign --force --sign - --options runtime "$app"
codesign --verify --strict --all-architectures "$app"
