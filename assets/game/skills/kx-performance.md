---
name: kx-performance
description: 定位卡顿并控制每帧内存开销。Profile stalls and limit per-frame allocations.
---

# Performance

Establish a repeatable input sequence. Measure guest simulation, transport and canvas draw separately before changing code. Compare median and high-percentile frame time and process memory after warmup. Use fixed-size pools, reuse draw buffers, avoid per-frame image decoding and bound pending input, snapshots and catch-up steps.

Make one change at a time. Compare the replay checksum and score before and after on KRun. Run a short reset loop to check for retained listeners, growth and orphaned child processes. Report measurements and machine architecture, including any untested target.
