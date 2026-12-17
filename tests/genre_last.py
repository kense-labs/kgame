"""Win by ordinary button inputs. No game snapshots are edited."""
L, R, U, D, A = 1, 2, 4, 8, 16


def _tap(key, repeats=1):
    return [(key, 1), (0, 1)] * repeats


def _move(x, y=0):
    return [(R if x > 0 else L, abs(x))] * bool(x) + [(D if y > 0 else U, abs(y))] * bool(y)


def win(g):
    if g == 40:
        return sum(([(key, n), (0, 50-n)] for key, n in [
            (R, 13), (L, 25), (L, 4), (R, 26), (R, 4), (L, 25), (L, 4), (R, 26)
        ]), [])
    if g == 41:
        serve = [(A, 1), (0, 28)]
        return [(R, 12)] + (serve + [(0, 47), (A, 1), (0, 28)]) * 2 + serve
    if g == 42:
        return [(R, 13), (R | A, 1), (0, 10)] * 2 + [(R | U, 13), (R | U | A, 1), (0, 10)]
    if g == 43:
        return sum(([(A, p), (0, 32)] for p in (20, 24, 16)), [])
    if g == 44:
        return _tap(A) + _tap(R) + _tap(A, 2)
    if g == 45:
        return _tap(R) + _tap(A, 2)
    if g == 46:
        return [(U, 37), (R, 99), (0, 40), (D, 37), (L, 99)]
    if g == 47:
        return _tap(U) + _tap(A) + _tap(R | D) + _tap(A) + _tap(R) + _tap(A)
    if g == 48:
        # Leave the reticle centred. Cycle the emitter once per crossing.
        shots = []
        t = 0
        for i in range(10):
            shots.extend(_tap(D if not i else U))
            t += 2
            gap = 1
            while abs(270 - abs(((t+gap)*5 + 263*i) % 1080 - 540)) > 26:
                gap += 1
            if gap > 1:
                shots.append((0, gap-1))
            shots += _tap(A)
            t += gap + 1
        return shots
    if g == 49:
        seq = []
        for dx, dy in [(-20, 8), (50, -16), (-30, 8), (-30, -12), (50, 24)]:
            seq.extend(_move(dx, dy) + _tap(A))
        return seq
    if g == 50:
        return sum((_move(dx) + [(0, length-abs(dx))] for dx, length in
                    [(-18, 60), (18, 60), (18, 45), (-12, 45), (-24, 37), (24, 37)]), [])
    if g == 51:
        return [(A | k, n) for k, n in [(L | U, 16), (R | D, 22), (R | U, 16),
                                         (L | U, 26), (L | D, 19), (R | D, 40),
                                         (L | U, 27), (R | D, 34)]]
    if g == 52:
        return _tap(A) + [(A, 1), (0, 19)] * 10
    if g == 53:
        return [(R, 22), (D, 16), (0, 120), (R, 15), (0, 280)]
    if g == 54:
        return (_move(-50, 21) + [(0, 24)] + _move(0, -44) + _move(93) + [(0, 24)]
                + _move(-64, 33) + [(0, 24)])
    if g == 55:
        return (_tap(R, 3) + _tap(A) + (_tap(R, 7) + _tap(A)) * 2 + _tap(R, 3)
                + _tap(D, 2) + _tap(A) + _tap(D, 2) + _tap(A) + _tap(D, 2) + _tap(A)
                + _tap(L, 20))
    if g == 56:
        seq = []
        current = 1
        for n in [3, 1, 4, 2, 1, 2, 4, 3, 2, 4]:
            seq.extend(_tap(R, (n-current) % 4) + [(A, 1), (0, 8)])
            current = n
        return seq
    if g == 57:
        return sum((_move(dx, dy) + [(0, 12)] + _tap(A) for dx, dy in
                    [(-30, 15), (65, -30), (-55, 5), (20, 30), (40, -10)]), [])
    if g == 58:
        return _tap(A) + (_tap(R) + _tap(A)) * 4 + _tap(R, 2) + _tap(D) + _tap(L) + _tap(A)
    if g == 59:
        return [(A, 1), (0, 39)] + [(R | A, 1), (0, 39)] * 8
    raise ValueError(g)
