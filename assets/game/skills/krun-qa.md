---
name: krun-qa
description: 验证 KRun 模拟、回放与设备输入。Check guest execution, replays and device input.
---

# Cross-platform QA

Read run.py and the platform matrix. Verify KRun and knix are available. Check the guest architecture and source fingerprint and build a static Linux-musl guest for each supported architecture when sources change. Never run the guest directly. Run python3 run.py --check on each available host, and record actual results separately from cross-compilation.

Compare an identical input trace at fixed ticks on macOS ARM64, Linux ARM64 and x86_64, and Windows x64 where available. Test missing runtime, disconnected client, restart and clean shutdown. Exercise keyboard and focus changes in the native player. Verify touch only on supported targets. Do not claim native mobile execution or untested targets.
