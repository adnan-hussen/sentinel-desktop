#!/usr/bin/env python3
"""Prepare pinned Qwen weights and official Apple Silicon llama.cpp binaries."""
import hashlib
import json
from pathlib import Path
import subprocess
import tarfile

ROOT = Path(__file__).resolve().parent.parent
manifest = json.loads((ROOT / 'Resources/qwen-model-manifest.json').read_text())
runtime = ROOT / '.runtime/llama-qwen'
runtime.mkdir(parents=True, exist_ok=True)

def digest(path):
    h = hashlib.sha256()
    with path.open('rb') as f:
        for chunk in iter(lambda: f.read(4 * 1024 * 1024), b''):
            h.update(chunk)
    return h.hexdigest()

def fetch(url, path):
    path.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run(['curl', '-fL', '--retry', '2', '--connect-timeout', '20',
                    '--silent', '--show-error', url, '-o', str(path)], check=True)

archive = runtime / 'runtime.tar.gz'
if not archive.exists() or digest(archive) != manifest['runtimeArchiveSha256']:
    fetch('https://github.com/ggml-org/llama.cpp/releases/download/b12246/llama-b12246-bin-macos-arm64.tar.gz', archive)
if digest(archive) != manifest['runtimeArchiveSha256']:
    raise SystemExit('llama.cpp archive checksum mismatch')
if not (runtime / 'llama-b12246/llama-server').exists():
    with tarfile.open(archive) as tar:
        for member in tar.getmembers():
            target = (runtime / member.name).resolve()
            if runtime.resolve() not in target.parents:
                raise SystemExit('Unexpected archive path')
            if member.issym() and runtime.resolve() not in (target.parent / member.linkname).resolve().parents:
                raise SystemExit('Unexpected archive link')
        tar.extractall(runtime)

model = ROOT / '.models' / manifest['file']
if not model.exists() or model.stat().st_size != manifest['bytes'] or digest(model) != manifest['sha256']:
    fetch(f"https://huggingface.co/{manifest['repository']}/resolve/{manifest['revision']}/{manifest['file']}", model)
if model.stat().st_size != manifest['bytes'] or digest(model) != manifest['sha256']:
    raise SystemExit('Qwen model checksum mismatch')
for name, url in {
    'llama-LICENSE.txt': 'https://raw.githubusercontent.com/ggml-org/llama.cpp/b12246/LICENSE',
    'Qwen-LICENSE.txt': 'https://huggingface.co/Qwen/Qwen3.5-0.8B/resolve/main/LICENSE',
}.items():
    if not (runtime / name).exists():
        fetch(url, runtime / name)
print('Verified Qwen3.5 0.8B Q8 weights and llama.cpp b12246 are ready.')
