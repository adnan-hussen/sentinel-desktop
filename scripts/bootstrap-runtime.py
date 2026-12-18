#!/usr/bin/env python3
"""Fetch only Google's pinned Swift wrapper and macOS binary, without cloning repo history."""
import concurrent.futures
import hashlib
from pathlib import Path
import subprocess
import zipfile

ROOT = Path(__file__).resolve().parent.parent
DEST = ROOT / '.runtime' / 'LiteRTLM'
VERSION = 'v0.19.1'
BINARY_HASH = 'cedd331e78e94bf98ca8f2f28aeb3d543e20277fcd51570c12deed6d49524fb6'
FILES = {
    'Benchmark.swift': 'af27419b4a29aa743c6eae2fd25ce2c9da8506ba',
    'Config.swift': '7077e104ac6a7764e7139b63eb6e72cc4d4ddaa3',
    'Conversation.swift': 'a01aef26bf3c11eeff1554849d02bbd826ba7575',
    'EmbeddingEngine.swift': '2ba7eb4629b3c81089a921ecce9d68ae5a80d265',
    'EmbeddingEngineConfig.swift': '9af6c9b6f0365e7682af580693bcdbf54f5d607a',
    'Engine.swift': 'f5edbf6342700f1995bd402af9870a8f7223e7c1',
    'ExperimentalFlags.swift': '3b110881cb3b32fda5590f05c2ce3b4234d9a517',
    'LiteRTLMError.swift': '160bf954b0a3ecc08f067a2371b589f9b1ed3cec',
    'Message.swift': 'c611793da249d793221ae8a3d95ceb1f77ab33e0',
    'ModelInfo.swift': 'bb4495b38a8e3fdd17770e50839b356a774d23f1',
    'ResponseFormat.swift': 'e3c85c2b72aeb4540133f1d8709a2cc7b3c8b9d6',
    'Tool.swift': 'aa8463592595fc02877f09e5d58b7772c9e35f7c',
    'ToolManager.swift': '63a64aeb31196befa5283ee4f181d0e049cbe2ac',
}

def fetch(url, output):
    output.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run(['curl', '-L', '--fail', '--retry', '3', '--connect-timeout', '20',
                    '--silent', '--show-error', '-o', str(output), url], check=True)

def source(item):
    name, expected = item
    output = DEST / 'swift' / name
    def valid():
        if not output.exists(): return False
        data = output.read_bytes()
        return hashlib.sha1(b'blob ' + str(len(data)).encode() + b'\0' + data).hexdigest() == expected
    if not valid():
        fetch(f'https://raw.githubusercontent.com/google-ai-edge/LiteRT-LM/{VERSION}/swift/{name}', output)
    if not valid(): raise SystemExit(f'Integrity check failed: {name}')

def main():
    archive = ROOT / '.runtime' / 'CLiteRTLM_mac.xcframework.zip'
    if not archive.exists() or hashlib.file_digest(archive.open('rb'), 'sha256').hexdigest() != BINARY_HASH:
        fetch(f'https://github.com/google-ai-edge/LiteRT-LM/releases/download/{VERSION}/CLiteRTLM_mac.xcframework.zip', archive)
    if hashlib.file_digest(archive.open('rb'), 'sha256').hexdigest() != BINARY_HASH:
        raise SystemExit('Runtime checksum failed. Nothing was installed.')
    DEST.mkdir(parents=True, exist_ok=True)
    if not (DEST / 'CLiteRTLM_mac.xcframework').exists():
        with zipfile.ZipFile(archive) as z:
            for entry in z.infolist():
                target = (DEST / entry.filename).resolve()
                if not target.is_relative_to(DEST.resolve()): raise SystemExit('Unsafe archive path')
            z.extractall(DEST)
    with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
        list(pool.map(source, FILES.items()))
    license_path = DEST / 'LICENSE'
    if not license_path.exists():
        fetch(f'https://raw.githubusercontent.com/google-ai-edge/LiteRT-LM/{VERSION}/LICENSE', license_path)
    (DEST / 'Package.swift').write_text('''// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "LiteRTLM", platforms: [.macOS(.v14)],
    products: [.library(name: "LiteRTLM", targets: ["LiteRTLM"])],
    targets: [
        .binaryTarget(name: "CLiteRTLM_mac", path: "CLiteRTLM_mac.xcframework"),
        .target(name: "LiteRTLM", dependencies: ["CLiteRTLM_mac"], path: "swift")
    ])
''')
    print('Verified LiteRT-LM v0.19.1 macOS runtime and Swift sources are ready.')

if __name__ == '__main__': main()
