#!/bin/bash
set -euo pipefail

project_root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$project_root"
dist="$project_root/dist"
build="$project_root/.build/Release"
mkdir -p "$dist"

arguments=(
  -project PrismLauncher.xcodeproj -scheme PrismLauncher -configuration Release
  -destination 'platform=macOS,arch=arm64' -derivedDataPath "$build"
  ARCHS=arm64
)
if [[ -n "${PRISM_RELEASE_REPOSITORY:-}" ]]; then
  arguments+=("PRISM_RELEASE_REPOSITORY=$PRISM_RELEASE_REPOSITORY")
fi
if [[ -n "${PRISM_SWIFT_FLAGS:-}" ]]; then
  arguments+=("OTHER_SWIFT_FLAGS=$PRISM_SWIFT_FLAGS")
fi
xcodebuild "${arguments[@]}" -quiet build

stage="$(mktemp -d "$dist/.staging.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
app="$stage/PrismLauncher.app"
ditto "$build/Build/Products/Release/PrismLauncher.app" "$app"
codesign --verify --deep --strict "$app"
ditto -c -k --keepParent "$app" "$stage/PrismLauncher.zip"
unzip -tq "$stage/PrismLauncher.zip"
architecture="$(lipo -archs "$app/Contents/MacOS/PrismLauncher")"
if [[ "$architecture" != arm64 ]]; then
  printf 'Expected an arm64 executable, found %s\n' "$architecture" >&2
  exit 1
fi

dmgs=()
if [[ "${PRISM_SKIP_DMG:-0}" != 1 ]]; then
  mkdir "$stage/image"
  ditto "$app" "$stage/image/PrismLauncher.app"
  ln -s /Applications "$stage/image/Applications"
  if hdiutil create -volname PrismLauncher -srcfolder "$stage/image" -format UDZO "$stage/PrismLauncher.dmg" &&
     hdiutil verify "$stage/PrismLauncher.dmg"; then
    dmgs+=("PrismLauncher.dmg")
  else
    rm -f "$stage/PrismLauncher.dmg"
    # DiscRecording creates an HFS+ image without attaching it to the system.
    if hdiutil makehybrid -hfs -hfs-volume-name PrismLauncher \
         -o "$stage/PrismLauncher.dmg" "$stage/image" &&
       python3 Scripts/verify-hfs-image.py "$stage/PrismLauncher.dmg" "$app"; then
      dmgs+=("PrismLauncher.dmg")
    else
      rm -f "$stage/PrismLauncher.dmg"
      printf '%s\n' 'DMG creation or verification was unavailable on this host.' >&2
    fi
  fi
fi

(
  cd "$stage"
  shasum -a 256 PrismLauncher.zip ${dmgs[@]+"${dmgs[@]}"} > SHA256SUMS.txt
)
previous="$stage/previous.app"
if [[ -d "$dist/PrismLauncher.app" ]]; then mv "$dist/PrismLauncher.app" "$previous"; fi
mv "$app" "$dist/PrismLauncher.app"
mv "$stage/PrismLauncher.zip" "$dist/"
if [[ -f "$stage/PrismLauncher.dmg" ]]; then mv "$stage/PrismLauncher.dmg" "$dist/"; else rm -f "$dist/PrismLauncher.dmg"; fi
mv "$stage/SHA256SUMS.txt" "$dist/"
printf 'Release files are in %s\n' "$dist"
