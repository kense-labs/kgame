---
name: kx-levels
description: 规划路径、障碍和难度曲线。Tune paths, obstacles and difficulty.
---

# Level design

Sketch a start, a safe learning zone, a single challenge and a clear exit. Express bounds in world coordinates. Compute the maximum distance covered per tick and the player's collision extents before spacing obstacles. For platforms, verify jumps using the actual horizontal speed and gravity. For random layouts, use a seed and a bounded retry count with a known playable fallback.

Use KX data in game.k for the geometry. Read the same geometry when drawing. Check for overlap at spawn and at reset, walk a winning route with keyboard and touch, then replay the same steps via KRun. Report one measurable difficulty change.
