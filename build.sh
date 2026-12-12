#!/bin/zsh
set -euo pipefail
cd -- "${0:A:h}"
output="${1:-$PWD/Место на диске.app}"
mkdir -p "$output/Contents/MacOS"
/usr/bin/swiftc -swift-version 6 -parse-as-library -O -target "$(uname -m)-apple-macosx14.0" Cleaner.swift App.swift -o "$output/Contents/MacOS/Diskscope"
cp Info.plist "$output/Contents/Info.plist"
if /usr/bin/xattr -p com.apple.FinderInfo "$output" >/dev/null 2>&1; then
  /usr/bin/xattr -d com.apple.FinderInfo "$output"
fi
/usr/bin/codesign --force --sign - "$output"
printf '%s\n' "$output"
