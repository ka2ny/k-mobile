#!/usr/bin/env bash
# Generate ios/KHole.xcodeproj with one fixed XcodeGen release (both pipelines use this; a newer XcodeGen can
# change the generated project with no commit here). Run from anywhere: ios/tools/xcodegen.sh
set -euo pipefail
XCODEGEN_VERSION=2.49.1
here=$(cd "$(dirname "$0")/.." && pwd)
dir=${TMPDIR:-/tmp}/xcodegen-$XCODEGEN_VERSION
if [ ! -x "$dir/xcodegen/bin/xcodegen" ]; then
  rm -rf "$dir" && mkdir -p "$dir"
  curl -fsSL -o "$dir/xcodegen.zip" "https://github.com/yonaskolb/XcodeGen/releases/download/$XCODEGEN_VERSION/xcodegen.zip"
  unzip -q "$dir/xcodegen.zip" -d "$dir"
fi
"$dir/xcodegen/bin/xcodegen" --version | grep -q "$XCODEGEN_VERSION" || { echo "xcodegen is not $XCODEGEN_VERSION" >&2; exit 1; }
cd "$here" && "$dir/xcodegen/bin/xcodegen" generate
