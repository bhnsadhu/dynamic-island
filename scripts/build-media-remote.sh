#!/bin/bash
set -euo pipefail

if [[ $# -ne 1 || -z "$1" ]]; then
    printf 'Usage: %s /path/to/Application.app\n' "$0" >&2
    exit 2
fi

repo_path="$(cd "$(dirname "$0")/.." && pwd)"
source_path="$repo_path/Vendor/MediaRemoteAdapter"
app_path="$1"
temporary_path="$(mktemp -d "${TMPDIR:-/tmp}/dynamic-island-mediaremote.XXXXXX")"
trap 'rm -rf "$temporary_path"' EXIT

framework_path="$temporary_path/MediaRemoteAdapter.framework"
version_path="$framework_path/Versions/A"
mkdir -p "$version_path/Headers" "$version_path/Resources"

adapter_sources=(
    commands env get globals keys now_playing repeat seek send shuffle speed stream
)
sources=()
for source_name in "${adapter_sources[@]}"; do
    sources+=("$source_path/src/adapter/$source_name.m")
done
sources+=(
    "$source_path/src/private/MediaRemote.m"
    "$source_path/src/utility/helpers.m"
    "$source_path/src/utility/Debounce.m"
)

xcrun --sdk macosx clang \
    -dynamiclib -fobjc-arc -fblocks -fvisibility=default -O2 \
    -arch arm64 -arch x86_64 -mmacosx-version-min=14.0 \
    -I "$source_path/include" -I "$source_path/src" \
    -framework Foundation -framework AppKit -framework UniformTypeIdentifiers \
    -install_name '@rpath/MediaRemoteAdapter.framework/Versions/A/MediaRemoteAdapter' \
    -current_version 1.0.0 -compatibility_version 1.0.0 \
    "${sources[@]}" -o "$version_path/MediaRemoteAdapter"

cp "$source_path/include/MediaRemoteAdapter.h" "$version_path/Headers/"
cp "$source_path/Info.plist" "$version_path/Resources/Info.plist"
ln -s A "$framework_path/Versions/Current"
ln -s Versions/Current/MediaRemoteAdapter "$framework_path/MediaRemoteAdapter"
ln -s Versions/Current/Headers "$framework_path/Headers"
ln -s Versions/Current/Resources "$framework_path/Resources"

codesign --force --sign - --timestamp=none "$framework_path"
codesign --verify --strict "$framework_path"

mkdir -p "$app_path/Contents/Frameworks" "$app_path/Contents/Resources/MediaRemote"
ditto "$framework_path" "$app_path/Contents/Frameworks/MediaRemoteAdapter.framework"
cp "$source_path/bin/mediaremote-adapter.pl" "$app_path/Contents/Resources/MediaRemote/"
cp "$source_path/LICENSE" "$app_path/Contents/Resources/MediaRemote/LICENSE"
printf 'Built media adapter from pinned local source.\n'
