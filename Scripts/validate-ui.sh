#!/bin/bash
set -euo pipefail

project_root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$project_root"
build="$project_root/.build/ValidationBuild"
mkdir -p "$project_root/.build"
output="$(mktemp -d "$project_root/.build/UIValidation.XXXXXX")"
xcodebuild -project PrismLauncher.xcodeproj -scheme PrismLauncher -configuration Debug \
  -destination 'platform=macOS' -derivedDataPath "$build" -quiet build
open -n -W "$build/Build/Products/Debug/PrismLauncher.app" --args --validate "$output"
cat "$output/results.txt"
printf 'Screenshots are in %s\n' "$output"
if grep -q '^FAIL' "$output/results.txt"; then exit 1; fi
