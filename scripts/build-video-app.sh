#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
SENTINEL_ENABLE_VIDEO=1 SENTINEL_QWEN_APP_OUTPUT="$PWD/dist/Video/Sentinel.app" bash scripts/build-qwen-app.sh
