#!/usr/bin/env python3
"""Play the five projects produced by this workflow's macOS build on a native runner."""
import argparse
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import platform
import shutil
import subprocess
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[2]
# https://github.com/kense-labs/krun/releases/download/v2.2.0/SHA256SUMS
DIGESTS = {
    "linux-x86_64": "2ad59f980ed97cb892002b158ac0e918f6fdbfc6f24d8ef7efc271630cc35151",
    "linux-aarch64": "816f68c0c4f02fcb342493c73f3fa86764d6f7f416c453b28b2e2966d42bd7a3",
    "windows-x86_64": "923bf98a4bd595afcc2ead38ab786ddcebc01e83163db1e4f43d4bca9c956bf9",
}


def load(path):
    spec = importlib.util.spec_from_file_location(path.stem, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def install_runtime(folder, host):
    package = f"krun-v2.2.0-{host}"
    windows = host.startswith("windows-")
    archive = folder / (package + (".zip" if windows else ".tar.gz"))
    url = f"https://github.com/kense-labs/krun/releases/download/v2.2.0/{archive.name}"
    subprocess.run(["curl", "-fsSL", "--retry", "3", "--max-time", "60", url, "-o", archive],
                   check=True, timeout=270)
    if hashlib.sha256(archive.read_bytes()).hexdigest() != DIGESTS[host]:
        raise RuntimeError(f"SHA-256 mismatch for {archive.name}")
    # Preserve the Linux knix-bootstrap helper beside knix.
    shutil.unpack_archive(archive, folder)
    binary = folder / package / "bin"
    return binary / ("krun.exe" if windows else "krun"), binary / ("knix.exe" if windows else "knix")


def play(archive, folder, krun, knix):
    os.environ.pop("KX_HOME", None)
    os.environ.update(KRUN=str(krun), KRUN_KNIX_BIN=str(knix),
                      K=str(folder / "missing-k"), ZIG=str(folder / "missing-zig"))
    doctor = json.loads(subprocess.check_output([krun, "doctor"], timeout=20))
    if (doctor["backend"] != "knix" or not doctor["ready"]
            or not knix.samefile(doctor["knix_bin"])):
        raise RuntimeError(f"Expected the packaged knix runtime, got {doctor}")
    print(f"KRun ready on {doctor['os']} {doctor['arch']} with {knix}", flush=True)

    suite = load(ROOT / "tests/game_templates.py")
    with zipfile.ZipFile(archive) as starters:
        starters.extractall(folder)
    for mode in suite.TRACES:
        project = folder / mode
        # Git on Windows can check out the same launcher with CRLF line endings.
        launcher = project / "run.py"
        if launcher.read_text(encoding="utf-8") != (suite.ASSETS / "run.py").read_text(encoding="utf-8"):
            raise RuntimeError(f"Unexpected launcher in {mode}")
        runtime = load(launcher)
        settings = runtime.config(project / "game.json")
        if settings["mode"] != mode:
            raise RuntimeError(f"Wrong game in {mode}")
        arch = runtime.host_arch()
        guest = runtime.guest(arch)
        if guest != project / "prebuilt" / f"game-{arch}":
            raise RuntimeError(f"Expected a bundled guest in {mode}")
        # Exercise the extracted scripts, KX sources and guests, including the HTTP input loop.
        game = runtime.Game(str(krun), guest, settings)
        suite.exercise(game, mode)
        suite.http_test(project, game, mode)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("host", choices=DIGESTS)
    parser.add_argument("starters", type=Path)
    args = parser.parse_args()
    arch = platform.machine().lower()
    host = platform.system().lower() + "-" + {"amd64": "x86_64", "arm64": "aarch64"}.get(arch, arch)
    if host != args.host:
        parser.error(f"Expected {args.host}, running on {host}")
    with tempfile.TemporaryDirectory(prefix="kgame-") as tmp:
        folder = Path(tmp).resolve()
        krun, knix = install_runtime(folder, host)
        play(args.starters, folder / "games", krun, knix)


if __name__ == "__main__":
    main()
