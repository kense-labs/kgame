---
name: kx-audio
description: 为事件设计音效、音量与静音控制。Score game events and add mute controls.
---

# Sound and music

List the events that need sound. Create original short sounds with the target platform’s native audio system. Start silent, expose a mute switch and master gain, and suspend on focus loss. Use tick and event identity to deduplicate contact sounds across repeated frames. Ramp gain to avoid clicks and cap simultaneous voices.

Never open a microphone or play during automated checks. Check scheduling with an offline context, confirm mute schedules no audible nodes, and verify a restarted round releases all prior loops. Keep all decisions in the KRun guest independent of the audio clock.
