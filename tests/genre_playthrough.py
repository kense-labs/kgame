"""Win 60 games on a real Linux guest through the five normal player buttons.

Example: python3 -B tests/genre_playthrough.py path/to/game-aarch64
Use KRUN and KRUN_KNIX_BIN for the bundled runtime. Jobs run sequentially.
"""
import argparse
import json
import os
from pathlib import Path
import subprocess
import sys

# Isolated Python (-I) omits the sibling input scripts from sys.path.
sys.path.insert(0, str(Path(__file__).resolve().parent))

import genre_first
import genre_middle
import genre_last


def play(command, g, spatial, seconds):
    mode = 5 + 2*g + spatial
    def step(state, mask, ticks):
        payload = ','.join(map(str, [mode, seconds*20, mask, ticks] + state))
        result = subprocess.run(command + [payload], capture_output=True, timeout=6)
        result.check_returncode()
        data = json.loads(result.stdout)
        if spatial:
            bodies = data['objects']
            assert 1 < len(bodies) <= 192
            assert all(len(o) == 10 and min(o[5:8]) > 0 for o in bodies)
            assert len({(o[3], o[4]) for o in bodies}) > 1 or data['end']
        else:
            assert not data['objects']
        result = data['state']
        assert len(result) == 20 and all(type(n) is int and abs(n) <= 32767 for n in result)
        assert result[18] == data['end'] and result[5] >= 0
        return result

    state = step([], 0, 0)
    assert state[0] == state[18] == 0
    if spatial and g == 1:
        launch = step(state, 16, 1)
        assert launch[1:3] == state[1:3] and launch[7] > state[7], 'jump must gain altitude'
    if spatial and g == 9:
        # The first landing is offset in depth. Correct horizontal timing
        # alone must not allow the character to stand on that platform.
        miss = state
        for _ in range(8):
            miss = step(miss, 18, 4)
            if miss[18]:
                break
        assert miss[18] == 2 and miss[5] == 0, 'missed platform accepted'
    if spatial and g == 31:
        miss = state
        for _ in range(10):
            miss = step(miss, 0, 4)
        assert miss[18] == 2 and miss[5] == 0 and miss[3] == 400, 'missed gate accepted'
    if g == 3:
        # A held key cannot spend the same card twice. Unaffordable cards
        # stay in hand and the last redraw cannot grant a seventh hand.
        first = step(state, 16, 4)
        assert first[3] == 1 and first[5:7] == [1, 2]
        assert step(first, 16, 4)[1:8] == first[1:8]
        second = step(step(first, 0, 1), 17, 1)
        assert second[5:7] == [4, 1]
        refused = step(step(second, 0, 1), 17, 1)
        assert refused[5:7] == second[5:7] and refused[3] == second[3]
        discarded = state
        for _ in range(6):
            discarded = step(step(discarded, 0, 1), 8, 1)
        assert discarded[2] == 6 and discarded[18] == 2
    if g == 11:
        submitted = step(state, 16, 1)
        repeated = step(step(submitted, 0, 1), 16, 1)
        assert submitted[5] == repeated[5] == 1
    if g == 21:
        upgraded = step(step(step(state, 4, 1), 0, 1), 4, 1)
        assert upgraded[7] == 2
        for _ in range(2):
            upgraded = step(upgraded, 16, 1)
            for _ in range(10):
                upgraded = step(upgraded, 0, 4)
        assert upgraded[3] >= 3
        assert step(upgraded, 4, 1)[3] == upgraded[3]
    route = (genre_first, genre_middle, genre_last)[g//20].win(g)
    if spatial and g == 9:
        route = []
        for key in [4, 8, 8, 4, 4]:
            route += [(18 | key, 12), (18, 8), (0, 4)]
    if spatial and g == 31:
        route = []
        x = y = 0
        for u, v in [(-12,5), (12,0), (0,-8), (14,7), (-14,0), (0,8), (0,0)]:
            for _ in range(40):
                mask = (1 if x > u else 2 if x < u else 0) | (4 if y < v else 8 if y > v else 0)
                x += (u > x) - (u < x)
                y += (v > y) - (v < y)
                if route and route[-1][0] == mask:
                    route[-1] = (mask, route[-1][1] + 1)
                else:
                    route.append((mask, 1))
    for mask, ticks in route:
        while ticks and not state[18]:
            count = min(ticks, 4)
            state = step(state, mask, count)
            ticks -= count
        if state[18]:
            break
    if state[18] != 1:
        raise RuntimeError(f'genre {g}: did not win: {state}')
    return state


if __name__ == '__main__':
    args = argparse.ArgumentParser()
    args.add_argument('image', type=Path)
    args.add_argument('--start', type=int, default=0)
    args.add_argument('--stop', type=int, default=60)
    args.add_argument('--both', action='store_true')
    opt = args.parse_args()
    if not (0 <= opt.start < opt.stop <= 60):
        args.error('Expected a nonempty range of genre indices within 0..59')
    root = Path(__file__).resolve().parents[1] / 'assets/game/genres'
    command = [os.getenv('KRUN', 'krun'), 'run', '--', str(opt.image.resolve())]
    failed = []
    for g in range(opt.start, opt.stop):
        try:
            meta = json.loads((root / ('first', 'middle', 'last')[g//20]).with_suffix('.json').read_text())[g%20]
            state = play(command, g, 0, meta['seconds'])
            if opt.both:
                world = play(command, g, 1, meta['seconds'])
                if g not in (1, 9, 31, 48, 49):
                    assert world == state, 'shared rules diverged'
            print(f"PASS {g} {meta['title']} tick={state[0]} progress={state[5]}", flush=True)
        except Exception as error:
            print('FAILED', g, error, flush=True)
            failed.append(g)
    if failed:
        raise SystemExit(f'Failed genres: {failed}')
