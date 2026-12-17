#!/usr/bin/env python3
"""Stage the pinned KRun distribution and both KX guests for a macOS bundle."""
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
DIST = 'krun-v2.2.0-darwin-arm64'
HASHES = {
    'knix': '5c3b861e4319b3294b1e84e105ac974793805a9f28602d4600fa2c25dd6129a1',
    'krun': 'dbc6a566b20ba6194618e2e1ed62e34d4bc099d4dbcb0eb1fe5909dddfd050c6',
    'krun-vm': '29f5a76fe5f18bee774c431b92a59eec5b898eccb5c5f7bafecb68e82684ff6d',
}


def verify_arm_guest(path):
    # Check the linked ELF as a whole. A single object file built without
    # reserve_x18 (including libc) can still crash under knix on macOS.
    asm = subprocess.check_output(
        ['/usr/bin/xcrun', 'llvm-objdump', '-d', '--no-show-raw-insn', path],
        timeout=30)
    if not re.search(rb'^\s*[0-9a-f]+:\s+\w+', asm, re.MULTILINE):
        raise SystemExit(f'Could not inspect ARM instructions in {path}')
    if re.search(rb'^\s*[0-9a-f]+:.*\b[xw]18\b', asm, re.MULTILINE):
        raise SystemExit(f'{path} uses the macOS reserved register x18. Rebuild with -mcpu=generic+reserve_x18.')


def stage(contents):
    runtime = Path(os.environ.get('KGAME_KRUN_DIST', ROOT / 'target' / DIST))
    helpers = contents / 'Helpers'
    helpers.mkdir(exist_ok=True)
    for name, expected in HASHES.items():
        src = runtime / 'bin' / name
        if not src.is_file() or hashlib.sha256(src.read_bytes()).hexdigest() != expected:
            raise SystemExit(f'Expected {DIST}/bin/{name}. Set KGAME_KRUN_DIST to the verified release directory.')
        dest = helpers / name
        shutil.copyfile(src, dest)
        dest.chmod(0o755)
        subprocess.run(['codesign', '--force', '--sign', '-', dest], check=True)
    resources = contents / 'Resources'
    shutil.copyfile(runtime / 'LICENSE', resources / 'KRun-LICENSE')
    shutil.copyfile(ROOT / 'assets/game/kx/LICENSE', resources / 'KX-LICENSE')
    spec = importlib.util.spec_from_file_location('template', ROOT / 'assets/game/run.py')
    template = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(template)
    source = os.environ.get('KGAME_PREBUILT')
    folder = resources / 'prebuilt'
    folder.mkdir()
    os.environ.pop('KX_HOME', None)
    files = template.sources()
    if source:
        for name in ['manifest.json', 'game-aarch64', 'game-x86_64']:
            shutil.copyfile(Path(source) / name, folder / name)
    else:
        template.build(files, template.ARCHES, folder)
    data = json.loads((folder / 'manifest.json').read_text())
    if data['sources'] != template.fingerprint(files):
        raise SystemExit('KX source changed. Rebuild the precompiled guests.')
    for arch in template.ARCHES:
        path = folder / ('game-' + arch)
        if data['binaries'][arch] != template.binary_digest(path, arch):
            raise SystemExit(f'Invalid KX guest for {arch}')
        if arch == 'aarch64':
            verify_arm_guest(path)
        path.chmod(0o644)


if __name__ == '__main__':
    stage(Path(sys.argv[1]))
