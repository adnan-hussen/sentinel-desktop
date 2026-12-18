#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ "$(uname -m)" != "arm64" ]]; then
    echo "This first build targets Apple Silicon Macs." >&2
    exit 1
fi
python3 scripts/bootstrap-runtime.py
if [[ "${1:-}" != "--without-model" ]]; then
    bash scripts/download-model.sh
fi
swift build --cache-path .build/cache --config-path .build/config --security-path .build/security -c release --product Sentinel
APP="${SENTINEL_APP_OUTPUT:-$PWD/dist/Sentinel.app}"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/Models" "$APP/Contents/Frameworks"
cp .build/release/Sentinel "$APP/Contents/MacOS/Sentinel"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp .runtime/LiteRTLM/CLiteRTLM_mac.xcframework/macos-arm64_x86_64/libCLiteRTLM_mac.dylib "$APP/Contents/Frameworks/"
install_name_tool -id '@rpath/libCLiteRTLM_mac.dylib' "$APP/Contents/Frameworks/libCLiteRTLM_mac.dylib"
install_name_tool -add_rpath '@executable_path/../Frameworks' "$APP/Contents/MacOS/Sentinel"
if [[ "${1:-}" != "--without-model" ]]; then
    cp -c .models/gemma-4-E2B-it.litertlm "$APP/Contents/Resources/Models/gemma-4-E2B-it.litertlm"
fi
cp Resources/model-manifest.json "$APP/Contents/Resources/"
cp THIRD_PARTY_NOTICES.txt "$APP/Contents/Resources/"
cp .runtime/LiteRTLM/LICENSE "$APP/Contents/Resources/LiteRT-LM-LICENSE.txt"
CLANG_MODULE_CACHE_PATH="$PWD/.build/icon-cache" swift scripts/make-icon.swift "$APP/Contents/Resources/AppIcon.icns"
SIGNING_IDENTITY="${SENTINEL_SIGNING_IDENTITY:-$(security find-identity -v -p codesigning | awk '/Apple Development:|Developer ID Application:/ {print $2; exit}')}"
if [[ -z "$SIGNING_IDENTITY" ]]; then
    SIGNING_IDENTITY="-"
    echo "Warning: no Apple signing identity is available. Ad-hoc builds can require capture permissions to be granted again after each rebuild." >&2
else
    echo "Signing with an existing Apple identity so the app's designated requirement remains stable across rebuilds."
fi
codesign --force --timestamp=none --sign "$SIGNING_IDENTITY" "$APP/Contents/Frameworks/libCLiteRTLM_mac.dylib"
codesign --force --timestamp=none --sign "$SIGNING_IDENTITY" --identifier ae.sentinel.desktop "$APP"
codesign --verify --deep --strict "$APP"
echo "Built: $APP"
echo "Launch: open \"$APP\""
