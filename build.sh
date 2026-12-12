#!/bin/zsh
set -euo pipefail
cd -- "${0:A:h}"
output="${1:-$PWD/Место на диске.app}"
icon_stage="$(mktemp -d)"
trap 'find "$icon_stage" -depth -delete' EXIT
iconset="$icon_stage/AppIcon.iconset"
mkdir -p "$iconset" "$output/Contents/MacOS" "$output/Contents/Resources"
/usr/bin/swift DrawIcon.swift "$icon_stage/icon.png"
for pixels in 16 32 128 256 512; do
  /usr/bin/sips -z "$pixels" "$pixels" "$icon_stage/icon.png" --out "$iconset/icon_${pixels}x${pixels}.png" >/dev/null
  doubled=$((pixels * 2))
  /usr/bin/sips -z "$doubled" "$doubled" "$icon_stage/icon.png" --out "$iconset/icon_${pixels}x${pixels}@2x.png" >/dev/null
done
/usr/bin/iconutil -c icns "$iconset" -o "$output/Contents/Resources/AppIcon.icns"
/usr/bin/swiftc -swift-version 6 -parse-as-library -O -target "$(uname -m)-apple-macosx14.0" Cleaner.swift App.swift -o "$output/Contents/MacOS/Diskscope"
cp Info.plist "$output/Contents/Info.plist"
if /usr/bin/xattr -p com.apple.FinderInfo "$output" >/dev/null 2>&1; then
  /usr/bin/xattr -d com.apple.FinderInfo "$output"
fi
/usr/bin/codesign --force --sign - "$output"
printf '%s\n' "$output"
