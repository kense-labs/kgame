# Contributing to kgame

kgame targets Apple Silicon Macs. See the [build instructions](README.md) and [architecture](ARCHITECTURE.md) for the native K and KGPUI code.

1. Reproduce the problem with a disposable project and a local fixture where possible.
2. Add a regression test under `tests/` and run `make check` and the relevant suites. For UI changes, include the window size, appearance, and input method used.
3. Keep account tokens, signing credentials, private conversations, and personal documents out of commits and screenshots.
4. Describe the observed behavior and include the verification results with the pull request.

Contributions to kgame are licensed under the [MIT License](LICENSE). Preserve third-party terms and document new dependencies in [NOTICE](NOTICE).
