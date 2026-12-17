"""Deterministic playthroughs for the 20 Hz game guest, using normal controller inputs."""


def keys(seq):
    stream = []
    for key in seq:
        stream.extend([(dict(L=1, R=2, U=4, D=8, X=16)[key], 1), (0, 1)])
    return stream


def walk(pos, dest, width):
    x, y = dest % width - pos % width, dest // width - pos // width
    return ("L" if x < 0 else "R") * abs(x) + ("U" if y < 0 else "D") * abs(y)


def win(g):
    if g == 20:
        # Draft a cycle. Play it starting on a different card.
        return keys("XXXRXRXRX")
    if g == 21:
        fight = [(16, 1), (0, 39)]
        return keys("URU") + fight + keys("RU") + fight + fight
    if g == 22:
        return keys("XXXXXXRXXXXXXRXXXXX")
    if g == 23:
        # Pause extraction until downstream buffers empty.
        return [(1, 1), (2, 1), (0, 118), (1, 1), (0, 99), (1, 1), (0, 99), (1, 1), (0, 119)]
    if g == 24:
        return keys("XXRXXRXXRXXRXXRXXXD" + "XL" * 5 + "XDXXRXXRXXRXXRXX")
    if g == 25:
        sow = "XXRXXRUXXRXX"
        harvest = "DXLXLXLXD" + "RRXRX"
        finish = "UXXLUXXDXRXDLX"
        return keys(sow + harvest + finish)
    if g == 26:
        # Work, rest and meet the two locals in a four-action cycle.
        return keys("XRXRXRXR" * 4 + "XRXXXX")
    if g == 27:
        return [(0, 64)] + [(1, 1), (0, 11), (2, 1), (0, 51)] * 7
    if g == 28:
        return keys("XXXXXULXL" + "X" * 20 + "R" + "X" * 22 + "RU") + [(0, 800)]
    if g == 29:
        return keys("RRRUX") + [(0, 45)]
    if g == 30:
        return [(5, 9), (4, 21), (6, 14), (4, 13), (5, 14), (4, 9), (6, 7), (4, 10), (8, 9)]
    if g == 31:
        return [(6, 28), (16, 4), (4, 11), (16, 4), (2, 66), (16, 4), (8, 36), (16, 4), (1, 91)]
    if g == 32:
        return [(0, 11), (16, 1)] * 32 + [(0, 5)]
    if g == 33:
        # Alternate the starting player; hit only player one's first two targets.
        return [(0, 2), (16, 1), (0, 41), (16, 1), (0, 1955)]
    if g == 34:
        pos, trail = 0, []
        for a, b in [(16, 17), (13, 14), (22, 23), (13, 18)]:
            trail.extend(keys(walk(pos, a, 5) + "X" + walk(a, b, 5) + "X"))
            trail.append((0, 40))
            pos = b
        return trail
    if g == 35:
        return keys("ULULULLLUULLUUUUULLUUUUULLULLULRULUL")
    if g == 36:
        return keys("UULUDRRRRUDLLD")
    if g == 37:
        return keys("RRRRDDDDLLDDRRRRUUUURRDDDDRRUUUUUU" + "DDDDDDLLUUUULLDDDDLLLLLL")
    if g == 38:
        pos, trail = 0, []
        for ch in "STAREASTRATETEARSEAT":
            next_pos = "STARE".index(ch)
            trail.extend(keys(walk(pos, next_pos, 5) + "X"))
            pos = next_pos
        return trail
    if g == 39:
        # Launch eight ticks before the centre, accounting for acceleration.
        ticks, distance = [], 0
        while distance < 5000:
            distance += 10 + distance // 600
            ticks.append(distance)
        trail, previous = [], 0
        for n in range(10):
            start = next(t for t, x in enumerate(ticks) if x >= 420 + 475 * n) - 8
            trail.extend([(0, start - previous), (16, 1)])
            previous = start + 1
        return trail + [(0, len(ticks) - previous)]
    raise ValueError(g)
