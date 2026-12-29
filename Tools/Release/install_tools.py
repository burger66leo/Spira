#!/usr/bin/env python3
"""Explicitly install pinned Sparkle tools; no signing key generation or service writes."""
import hashlib
from pathlib import Path
import tarfile
import tempfile
import urllib.request
from model import ReleaseError,require,file_digest,atomic_json

VERSION='2.10.0'
SHA256='c2bf58aa8387266ac179357b1415d6f2635f044da8be41042af32425dae6da0c'
URL=f'https://github.com/sparkle-project/Sparkle/releases/download/{VERSION}/Sparkle-{VERSION}.tar.xz'

def install(root):
    base=Path(root)/'.build/release-tools';base.mkdir(parents=True,exist_ok=True)
    archive=base/f'Sparkle-{VERSION}.tar.xz'
    if not archive.exists():
        with urllib.request.urlopen(URL,timeout=60) as response:
            with tempfile.NamedTemporaryFile(dir=base,delete=False) as f:
                temp=Path(f.name)
                try:
                    while chunk:=response.read(1024*1024):f.write(chunk)
                except BaseException:
                    temp.unlink(missing_ok=True);raise
        require(file_digest(temp)==SHA256,'Sparkle release digest mismatch')
        temp.replace(archive)
    require(file_digest(archive)==SHA256,'Sparkle archive digest mismatch')
    destination=base/f'Sparkle-{VERSION}'
    if not destination.exists():
        with tarfile.open(archive) as tar:tar.extractall(destination,filter='data')
    record={name:file_digest(destination/'bin'/name) for name in ['generate_appcast','sign_update','generate_keys']}
    from model import read_json
    expected=read_json(Path(root)/'Tools/Release/sparkle-tools.json')['tools']
    require(record==expected,'Extracted Sparkle tools differ from pinned tool digests')
    atomic_json(destination/'tool-digests.json',record)
    print(f'Installed verified Sparkle {VERSION}; signing keys were not generated')

if __name__=='__main__':
    try:install(Path(__file__).resolve().parents[2])
    except (OSError,ReleaseError) as error:raise SystemExit(str(error))
