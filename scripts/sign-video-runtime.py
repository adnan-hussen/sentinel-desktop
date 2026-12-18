#!/usr/bin/env python3
"""Sign nested Mach-O files before sealing the app; model/data files stay resources."""
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import subprocess
import sys

root, identity = Path(sys.argv[1]), sys.argv[2]
magic = {b'\xcf\xfa\xed\xfe', b'\xfe\xed\xfa\xcf', b'\xca\xfe\xba\xbe', b'\xbe\xba\xfe\xca', b'\xca\xfe\xba\xbf'}
files = []
for path in root.rglob('*'):
    if path.is_file() and not path.is_symlink():
        with path.open('rb') as handle:
            if handle.read(4) in magic:
                files.append(path)

def sign(path):
    subprocess.run(['codesign', '--force', '--timestamp=none', '--sign', identity, str(path)], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)

with ThreadPoolExecutor(max_workers=4) as pool:
    list(pool.map(sign, files))
print(f'Signed {len(files)} native video runtime files.')
