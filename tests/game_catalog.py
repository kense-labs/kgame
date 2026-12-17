"""Create every advertised genre in 2D and 3D using the packaged desktop CLI."""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile


def check(contents, home):
    binary = contents / 'MacOS/Kgame'
    env = dict(PATH='/usr/bin:/bin', HOME=str(home), KGAME_MARKET_OFFLINE='1',
               KRUN=str(contents / 'Helpers/krun'), KRUN_KNIX_BIN=str(contents / 'Helpers/knix'),
               K=str(home / 'no-compiler'), ZIG=str(home / 'no-zig'))

    def cli(*args, exit_code=0):
        result = subprocess.run([binary, '--cli', 'game', *args], env=env, cwd=home,
                                capture_output=True, encoding='utf-8', timeout=30)
        if result.returncode != exit_code:
            raise RuntimeError(f"game {args[0]} exited with {result.returncode}: {result.stdout} {result.stderr}")
        return result.stdout.strip()

    catalog = [line.split('  ', 2) for line in cli('genres').splitlines()]
    slugs = {row[0] for row in catalog}
    if len(slugs) != 60 or len(slugs) != len(catalog) or not {'fighting', 'open-world'}.issubset(slugs):
        raise RuntimeError("Missing or duplicate genre ID")
    briefs = set()
    played = set()
    rooms = {'massively-multiplayer', 'board-game', 'party', 'sports', 'battle-arena',
             'battle-royale', 'co-op', 'team-challenge'}
    for slug, name, base in catalog:
        for dimension in ['2d', '3d']:
            with tempfile.TemporaryDirectory(prefix='Game 原型 ', dir=home) as parent:
                root = Path(parent)
                game = Path(cli('new', f'{dimension}-{slug}', root))
                if game.name != f'{dimension}-{slug}':
                    raise RuntimeError(f"Game folder does not identify the requested genre: {game.name}")
                expected = f'{dimension}-{slug}'
                if base.split()[1 if dimension == '2d' else -1] != expected:
                    raise RuntimeError(f'Catalog incorrectly maps {expected}')
                settings = json.loads((game / 'game.json').read_text())
                if not settings.get('target') or not settings['tagline'] or not settings['title']:
                    raise RuntimeError(f'Incomplete project for {expected}')
                if game.parent.resolve() != root.resolve() or json.loads((game / 'game.json').read_text())['mode'] != expected:
                    raise RuntimeError(f"Incorrect {dimension} base for {slug}")
                document = (game / 'GAME_BRIEF.md').read_text()
                title = name.split(' · ')[0]
                if not document.startswith(f'# {dimension.upper()} · {title}\n') or document in briefs:
                    raise RuntimeError(f"Incorrect brief for {slug}")
                if ('same LAN' in document) != (slug in rooms):
                    raise RuntimeError(f"Incorrect multiplayer instructions for {expected}")
                if ('Right-drag to orbit' in document) != (dimension == '3d'):
                    raise RuntimeError(f"Incorrect camera instructions for {expected}")
                briefs.add(document)
                if 'GAME_BRIEF.md' not in (game / 'AGENTS.md').read_text():
                    raise RuntimeError("Missing link for agents")
                if expected not in played:
                    smoke = subprocess.check_output([sys.executable, '-IB', game / 'run.py', '--check'],
                                                    env=env, cwd=root, timeout=20, encoding='utf-8').strip()
                    print(smoke, flush=True)
                    # Packaged checks must use the embedded launcher, even in a modified project.
                    (game / 'run.py').write_text('raise SystemExit("Unexpected project launcher")\n')
                    if not smoke.startswith('PASS KX / KRun ') or not smoke.endswith(' ' + expected):
                        raise RuntimeError(f"Unexpected {expected} smoke result: {smoke}")
                    if cli('check', game) != smoke:
                        raise RuntimeError(f"Packaged smoke result differs for {expected}")
                    result = cli('regression', game)
                    if result != f'{smoke} regression | movement, restart, replay, timeout':
                        raise RuntimeError(f"Unexpected {expected} regression result: {result}")
                    # The app must play without executing the project's Python
                    # or reading its web export, including paths with spaces.
                    (game / 'index.html').unlink()
                    script = game / 'run.py'
                    script.rename(game / 'disabled.py')
                    player = contents / 'Helpers/kgame-player'
                    result = subprocess.run([player, '--check', game], env=env, cwd=home,
                                            capture_output=True, encoding='utf-8', timeout=30)
                    if result.returncode or result.stdout.strip() != f'kgame-player: {expected} OK':
                        raise RuntimeError(f"Native {expected} failed: {result.stdout} {result.stderr}")
                    audit = json.loads(subprocess.check_output([player, '--audit', game], env=env,
                                                              cwd=home, timeout=30, encoding='utf-8'))
                    if audit['mode'] != expected or not audit['ok'] or audit['passed'] < 8:
                        raise RuntimeError(f'Native audit failed: {audit}')
                    (game / 'disabled.py').rename(script)
                    if not played:
                        (game / 'game.k').unlink()
                        for action in ('check', 'regression'):
                            error = cli(action, game, exit_code=1)
                            if 'game.json, game.k and run.py' not in error or 'PASS' in error:
                                raise RuntimeError(f"Unexpected missing-file report for {action}: {error}")
                    played.add(expected)
    assert len(played) == len(briefs) == 120
    print(f'PASS {len(catalog)} unique genres, {len(briefs)} distinct briefs, {len(played)} native variants')


if __name__ == '__main__':
    with tempfile.TemporaryDirectory() as tmp:
        check(Path(sys.argv[1]).resolve() / 'Contents', Path(tmp))
