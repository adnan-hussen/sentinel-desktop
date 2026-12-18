#!/usr/bin/env python3
"""Download and verify the local video runtime and trained models; never installs system packages."""
import hashlib
import json
from pathlib import Path
import subprocess
import tarfile
from concurrent.futures import ThreadPoolExecutor

ROOT = Path(__file__).resolve().parent.parent
DEST = ROOT / '.runtime/video'
MANIFEST = json.loads((ROOT / 'Resources/video-model-manifest.json').read_text())
SOURCES = {
    'models/forgery.onnx': 'https://huggingface.co/onnx-community/Deep-Fake-Detector-v2-Model-ONNX/resolve/4ea3d66dfb1bedca29727c6a0c6fa061d5f3f9c9/onnx/model_quantized.onnx',
    'models/preprocessor_config.json': 'https://huggingface.co/onnx-community/Deep-Fake-Detector-v2-Model-ONNX/resolve/4ea3d66dfb1bedca29727c6a0c6fa061d5f3f9c9/preprocessor_config.json',
    'models/config.json': 'https://huggingface.co/onnx-community/Deep-Fake-Detector-v2-Model-ONNX/resolve/4ea3d66dfb1bedca29727c6a0c6fa061d5f3f9c9/config.json',
    'models/syncnet-pinned.model': 'https://huggingface.co/lithiumice/syncnet/resolve/16abbb51f33a0f34acd9add2ad0741bce6496531/syncnet_v2.model',
    'models/PURE_TSCAN.pth': 'https://raw.githubusercontent.com/ubicomplab/rPPG-Toolbox/b7500b848f84ad7f86e277b4612563b69f4f88f9/final_model_release/PURE_TSCAN.pth',
    'vendor/SyncNetModel.py': 'https://raw.githubusercontent.com/joonson/syncnet_python/907c0b579c2e2d83f0eae1b2ac9e720cde4e5623/SyncNetModel.py',
    'vendor/TS_CAN.py': 'https://raw.githubusercontent.com/ubicomplab/rPPG-Toolbox/b7500b848f84ad7f86e277b4612563b69f4f88f9/neural_methods/model/TS_CAN.py',
}

def sha(path):
    value = hashlib.sha256()
    with path.open('rb') as handle:
        for chunk in iter(lambda: handle.read(4 * 1024 * 1024), b''):
            value.update(chunk)
    return value.hexdigest()

def fetch(url, path):
    path.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run(['curl', '-fL', '--retry', '2', '--connect-timeout', '20', '--silent', '--show-error', url, '-o', str(path)], check=True)

def asset(entry):
    path = DEST / entry['path']
    if not path.exists() or sha(path) != entry['sha256']:
        fetch(SOURCES[entry['path']], path)
    if sha(path) != entry['sha256']:
        raise RuntimeError('Video model checksum failed: ' + entry['path'])

DEST.mkdir(parents=True, exist_ok=True)
with ThreadPoolExecutor(max_workers=4) as pool:
    list(pool.map(asset, MANIFEST['files']))
archive = DEST / 'python.tar.gz'
if not archive.exists() or sha(archive) != MANIFEST['python']['archiveSha256']:
    fetch('https://github.com/astral-sh/python-build-standalone/releases/download/20261026/cpython-3.12.16%2B20261026-aarch64-apple-darwin-install_only_stripped.tar.gz', archive)
if sha(archive) != MANIFEST['python']['archiveSha256']:
    raise RuntimeError('Python runtime checksum failed')
if not (DEST / 'python/bin/python3').exists():
    with tarfile.open(archive) as tar:
        for member in tar.getmembers():
            target = (DEST / member.name).resolve()
            if DEST.resolve() not in target.parents:
                raise RuntimeError('Unexpected runtime archive path')
            if member.issym() and DEST.resolve() not in (target.parent / member.linkname).resolve().parents:
                raise RuntimeError('Unexpected runtime archive link')
        tar.extractall(DEST)
lock = (ROOT / 'scripts/video-requirements.lock').read_bytes()
stamp = DEST / 'dependencies.sha256'
lock_hash = hashlib.sha256(lock).hexdigest()
if not stamp.exists() or stamp.read_text() != lock_hash:
    subprocess.run([str(DEST / 'python/bin/python3'), '-m', 'pip', 'install', '-r', str(ROOT / 'scripts/video-requirements.lock')], check=True)
    stamp.write_text(lock_hash)
license_file = DEST / 'vendor/rPPG-LICENSE.txt'
if not license_file.exists():
    fetch('https://raw.githubusercontent.com/ubicomplab/rPPG-Toolbox/b7500b848f84ad7f86e277b4612563b69f4f88f9/LICENSE', license_file)
print('Verified trained visual-forgery, SyncNet, TS-CAN models and local video runtime.')
