"""Input-only solutions for the first twenty games. One tick is 50 ms."""
L, R, U, D, A = 1, 2, 4, 8, 16


def tap(*keys):
    return [step for key in keys for step in ((key, 1), (0, 1))]


def win(g):
    if g == 0:
        return [(R | D, 30), (A, 1), (0, 17)] * 6
    if g == 1:
        return [(U, 15), (R, 30), (D, 5), (L, 6), (D, 22), (L, 24), (U, 12)]
    if g == 2:
        return tap(U, U, A) * 5
    if g == 3:
        return tap(A, L, A, D, A, R, A, D, A)
    if g == 4:
        return tap(A, R, A, D, A, L, A, U) * 3
    if g == 5:
        return tap(A, A, A, U, A, A, A, U)
    if g == 6:
        return [(0, 31)] + [pair for n in (30, 26, 18, 25, 30, 26)
                            for pair in [(A, 1), (0, n-1)]]
    if g == 7:
        return tap(A, D, U, A, R, R, R, A, R, R, R, A)
    if g == 8:
        return tap(R, U, R, R, A, R, R, D, R)
    if g == 9:
        return [(R | A, 20), (0, 4)] * 5
    if g == 10:
        return [(A, 25), (L | A, 36), (0, 1), (L | A, 42)]
    if g == 11:
        return tap(A, A, R, A, R, A) + [(0, 118)]
    if g == 12:
        return tap(A, R) * 7
    if g == 13:
        return [(R, 1), (0, 12)] * 3 + tap(U, L) + [(0, 130)] + tap(A, L) + [(0, 180)] + tap(A) + [(0, 260)]
    if g == 14:
        return tap(A, R, A, A, A, A, A, A, A, A)
    if g == 15:
        return [(D, 13), (R, 72), (U, 13), (D, 13), (L, 72)]
    if g == 16:
        return tap(U, R, A, U, R, A, L, L, L, A, L, A)
    if g == 17:
        return tap(U, R, U) + [(0, 370)] + tap(A, A, A)
    if g == 18:
        return tap(R,R, R,R,A, R,R,R, R,R,R, R,R, R,R,R, R, R,R, R)
    if g == 19:
        return (tap(U, U, R, A) + [(0, 82)]) * 5
    raise ValueError(g)
