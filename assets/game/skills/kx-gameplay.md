---
name: kx-gameplay
description: 定义操作、反馈和胜负条件。Design controls, feedback and win conditions.
---

# Gameplay

Read game.json and game.k. Keep native render state in the KRun snapshot. Play one round or trace the current fixed-step update. State the player's goal, main verb and failure condition in one sentence. Change the smallest set of simulation rules that implements the request. Keep all timers, points and win/loss checks in the KX guest. Map input to actions, never to direct state changes in the renderer.

Check restart, pause/resume, the final tick, simultaneous outcomes and held buttons. Run python3 run.py --check under KRun and report a concrete input sequence, its expected score and the observed result.
