---
name: kx-animation
description: 用状态和帧节奏表现移动与碰撞。Animate motion and contacts from game state.
---

# Character animation

Identify visible states such as idle, moving, airborne, contact and recovery. Select poses from the simulation tick and state transitions sent by the guest. Interpolate two confirmed positions for display, clamping after pauses or teleports. Keep visual offsets separate from collision boxes. Reuse paths or sprites and respect reduced motion.

Use an original silhouette with a readable direction at the smallest viewport. Review takeoff, landing, reversal and restart at slow and full speed. Verify the input trace produces the same score with animation disabled.
