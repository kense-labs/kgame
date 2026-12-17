"""Verify native upgrades against unmodified game projects from older builds.

python3 -IB tests/legacy_game.py path/to/kgame-player old/tide old/3d-card-game
All changes are made in a disposable fixture. The old project's scripts,
manifest and binaries are never executed.
"""
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile


def check(player, stock):
    with tempfile.TemporaryDirectory(prefix='kgame-legacy-') as tmp:
        home = Path(tmp)
        project = home / 'game'
        project.mkdir()
        for name in ('game.k', 'game.json'):
            shutil.copyfile(stock / name, project / name)
        for name in ('kx', 'genres'):
            if (stock / name).is_dir():
                shutil.copytree(stock / name, project / name)
        # An unmodified legacy game must use the app's guest even if the
        # project still contains a stale binary or has lost its prebuilt.
        env = dict(PATH='/usr/bin:/bin', HOME=str(home), TMPDIR=str(home),
                   K=str(home / 'missing-k'), ZIG=str(home / 'missing-zig'))

        def probe():
            before = {p: p.stat().st_mtime_ns for p in project.rglob('*')}
            result = subprocess.run([player, '--check', project], env=env, cwd=home,
                                    capture_output=True, text=True, timeout=10)
            assert before == {p: p.stat().st_mtime_ns for p in project.rglob('*')}
            return result

        result = probe()
        assert result.returncode == 0, result.stderr
        old = project / 'prebuilt'
        old.mkdir()
        (old / 'manifest.json').write_text('{"sources":"obsolete","binaries":{}}')
        result = probe()
        assert result.returncode == 0, result.stderr
        for source in ('game.k', 'kx/src/domain/ecs.k', 'genres/first.k'):
            path = project / source
            if path.is_file():
                original = path.read_bytes()
                path.write_bytes(original + b'\n// local game edits\n')
                result = probe()
                assert result.returncode != 0 and 'Install K and Zig' in result.stderr, result
                path.write_bytes(original)
        print(f'PASS {stock.name} bundled upgrade, source edits require rebuild, project preserved')


if __name__ == '__main__':
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    for fixture in sys.argv[2:]:
        check(Path(sys.argv[1]).resolve(), Path(fixture))
