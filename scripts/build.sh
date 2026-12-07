#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
configuration="${CONFIGURATION:-release}"
swift build -c "$configuration"
bin_path="$(swift build -c "$configuration" --show-bin-path)"
app_path="$PWD/build/Dynamic Island.app"
mkdir -p "$app_path/Contents/MacOS" "$app_path/Contents/Resources"
cp "$bin_path/DynamicIsland" "$app_path/Contents/MacOS/DynamicIsland"
cp Resources/Info.plist "$app_path/Contents/Info.plist"
swift scripts/make-icon.swift "$PWD/build"
cp build/AppIcon.icns "$app_path/Contents/Resources/AppIcon.icns"
codesign --force --sign - "$app_path"
codesign --verify --strict "$app_path"
ditto -c -k --sequesterRsrc --keepParent "$app_path" "$PWD/build/Dynamic-Island-macOS.zip"
printf 'Built %s\n' "$app_path"
if [[ "${1:-}" == "--install" ]]; then
    install_path="$HOME/Applications/Dynamic Island.app"
    mkdir -p "$HOME/Applications"
    if [[ -e "$install_path" ]]; then
        printf 'An app already exists at %s. Quit it and replace it manually.\n' "$install_path" >&2
        exit 1
    fi
    ditto "$app_path" "$install_path"
    printf 'Installed %s\n' "$install_path"
fi
