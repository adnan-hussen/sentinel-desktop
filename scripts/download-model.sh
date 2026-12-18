#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .models
MODEL=".models/gemma-4-E2B-it.litertlm"
EXPECTED="181938105e0eefd105961417e8da75903eacda102c4fce9ce90f50b97139a63c"
if [[ -f "$MODEL" ]] && [[ "$(shasum -a 256 "$MODEL" | cut -d ' ' -f 1)" == "$EXPECTED" ]]; then
    echo "Verified Gemma 4 E2B model is already installed."
    exit 0
fi
echo "Downloading real Gemma 4 E2B weights (2.59 GB). Interrupted downloads can be resumed."
curl -L --fail --http1.1 --retry 5 --retry-all-errors --connect-timeout 30 -C - -o "$MODEL" \
    'https://huggingface.co/litert-community/gemma-4-E2B-it-litert-lm/resolve/3d48132a00cf76de57d926de30f5c5c5ed9b8c0d/gemma-4-E2B-it.litertlm'
ACTUAL="$(shasum -a 256 "$MODEL" | cut -d ' ' -f 1)"
if [[ "$ACTUAL" != "$EXPECTED" ]]; then
    echo "Model integrity check failed. The app will not load these weights." >&2
    exit 1
fi
echo "Gemma 4 E2B downloaded and verified."
