#!/bin/zsh
set -euo pipefail
cd -- "${0:A:h}"
check_dir="$(mktemp -d)"
trap 'find "$check_dir" -depth -delete' EXIT
/usr/bin/swiftc -swift-version 6 -parse-as-library Cleaner.swift SmokeCheck.swift -o "$check_dir/check"
"$check_dir/check" "$check_dir/home"
