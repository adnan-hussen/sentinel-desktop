#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
python3 scripts/bootstrap-runtime.py
python3 scripts/bootstrap-qwen.py
if [[ "${SENTINEL_ENABLE_VIDEO:-0}" == "1" ]]; then
    python3 scripts/bootstrap-video.py
fi
swift build --cache-path .build/cache --config-path .build/config --security-path .build/security -c release --product Sentinel
APP="${SENTINEL_QWEN_APP_OUTPUT:-$PWD/dist/Qwen/Sentinel.app}"
# Never overwrite an earlier Qwen edition either: preserve it if the script is rerun.
if [[ -e "$APP" ]]; then
    APP="$(dirname "$APP")-$(date +%Y%m%d-%H%M%S)/Sentinel.app"
fi
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/Models" "$APP/Contents/Frameworks" "$APP/Contents/Helpers/Qwen"
cp .build/release/Sentinel "$APP/Contents/MacOS/Sentinel"
cp Resources/Info.plist "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c 'Set CFBundleName Sentinel' "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c 'Set CFBundleDisplayName Sentinel' "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c 'Set CFBundleIdentifier ae.sentinel.desktop.qwen' "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c 'Set CFBundleShortVersionString 0.1.8' "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c 'Set CFBundleVersion 10' "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c 'Add SentinelModelBackend string qwen' "$APP/Contents/Info.plist"
cp .runtime/LiteRTLM/CLiteRTLM_mac.xcframework/macos-arm64_x86_64/libCLiteRTLM_mac.dylib "$APP/Contents/Frameworks/"
install_name_tool -id '@rpath/libCLiteRTLM_mac.dylib' "$APP/Contents/Frameworks/libCLiteRTLM_mac.dylib"
install_name_tool -add_rpath '@executable_path/../Frameworks' "$APP/Contents/MacOS/Sentinel"
cp -c .models/Qwen3.5-0.8B-Q8_0.gguf "$APP/Contents/Resources/Models/"
cp Resources/qwen-model-manifest.json "$APP/Contents/Resources/"
cp -R .runtime/llama-qwen/llama-b12246/. "$APP/Contents/Helpers/Qwen/"
mv "$APP/Contents/Helpers/Qwen/LICENSE" "$APP/Contents/Resources/llama-archive-LICENSE.txt"
cp .runtime/llama-qwen/*-LICENSE.txt "$APP/Contents/Resources/"
cp THIRD_PARTY_NOTICES.txt "$APP/Contents/Resources/"
cp .runtime/LiteRTLM/LICENSE "$APP/Contents/Resources/LiteRT-LM-LICENSE.txt"
if [[ -f dist/Update/Sentinel.app/Contents/Resources/AppIcon.icns ]]; then
    cp dist/Update/Sentinel.app/Contents/Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
else
    CLANG_MODULE_CACHE_PATH="$PWD/.build/icon-cache" swift scripts/make-icon.swift "$APP/Contents/Resources/AppIcon.icns"
fi
SIGNING_IDENTITY="${SENTINEL_SIGNING_IDENTITY:-$(security find-identity -v -p codesigning | awk '/Apple Development:|Developer ID Application:/ {print $2; exit}')}"
SIGNING_IDENTITY="${SIGNING_IDENTITY:--}"
if [[ "${SENTINEL_ENABLE_VIDEO:-0}" == "1" ]]; then
    VIDEO="$APP/Contents/Resources/Video"
    mkdir -p "$VIDEO/models" "$VIDEO/vendor"
    cp -cR .runtime/video/python "$VIDEO/python"
    cp -c .runtime/video/models/forgery.onnx .runtime/video/models/syncnet-pinned.model .runtime/video/models/PURE_TSCAN.pth "$VIDEO/models/"
    cp .runtime/video/models/config.json .runtime/video/models/preprocessor_config.json "$VIDEO/models/"
    cp .runtime/video/vendor/*.py .runtime/video/vendor/*LICENSE* "$VIDEO/vendor/"
    cp scripts/video_worker.py "$VIDEO/"
    cp Resources/video-model-manifest.json "$VIDEO/"
    cp Resources/VIDEO_NOTICES.txt "$VIDEO/"
    /usr/libexec/PlistBuddy -c 'Add SentinelVideoEnabled bool true' "$APP/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c 'Set CFBundleShortVersionString 0.2.1' "$APP/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c 'Set CFBundleVersion 12' "$APP/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c 'Set NSScreenCaptureUsageDescription Sentinel checks selected app windows and playing videos and their sound. Temporary video and sound are removed after checking.' "$APP/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c 'Add NSAudioCaptureUsageDescription string Sentinel checks sound from selected apps to compare speech with mouth movements. It does not record your microphone.' "$APP/Contents/Info.plist"
    python3 scripts/sign-video-runtime.py "$VIDEO/python" "$SIGNING_IDENTITY"
fi
while IFS= read -r -d '' file; do
    codesign --force --timestamp=none --sign "$SIGNING_IDENTITY" "$file"
done < <(find "$APP/Contents/Helpers/Qwen" -type f \( -name '*.dylib' -o -perm +111 \) -print0)
codesign --force --timestamp=none --sign "$SIGNING_IDENTITY" "$APP/Contents/Frameworks/libCLiteRTLM_mac.dylib"
codesign --force --timestamp=none --sign "$SIGNING_IDENTITY" --identifier ae.sentinel.desktop.qwen "$APP"
codesign --verify --deep --strict "$APP"
echo "Built separately: $APP"
