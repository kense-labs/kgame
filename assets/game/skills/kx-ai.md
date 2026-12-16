---
name: kx-ai
description: 设计可复现的巡逻、追踪和避障。Build deterministic steering and avoidance.
---

# Game AI

Define observation range and an explicit state machine for idle, patrol, approach, avoid and recover. Compute decisions on fixed ticks inside KX. Use bounded search and stable entity ordering for ties. Do not use rendering frame rate, host time or network calls. Limit turn rate and maximum speed to keep movement readable.

Trace the same seed twice inside KRun. Check blocked paths, target loss, crossing a boundary and the absence of a target. Include at least one player counterplay route and measure how often the expensive search runs.
