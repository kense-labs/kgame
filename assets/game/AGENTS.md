# kgame project

Keep gameplay in game.k and genres/*.k with the included KX modules. For a genre project, find the slug after the dimension prefix in run.py GENRES. Indices 0–19 use genres/first.k, 20–39 use genres/middle.k and 40–59 use genres/last.k. Update the corresponding rule, its control text and the target in game.json together. Keep mode IDs stable and preserve the 20-field snapshot for recordings. Use fixed steps, bounded storage and repeatable input. Run the Linux guest exclusively through KRun and knix. Preserve unrelated user changes and use original or licensed assets.

Play in kgame opens an independent native window on macOS. Keep game.json and the guest's state, goal, objects and end fields compatible with the selected mode. Editing index.html affects only the five legacy web exports. Never require a server, browser or WebView for native play.

Run `python3 run.py --check` and `python3 run.py --regression` after changing gameplay. Test start, movement, pause, focus loss, restart and closing the native window. Check each supported host separately and state any test gaps. Do not publish or open network access on the user's behalf without authorization.

If kgame MCP is available, check the bound project before running its playtests. Use the same recording before and after a gameplay change. Treat a marker as test data. Report what was observed, including any change in rules or duration that prevents comparison.

For 3D, edit genres/world.k and the bundled KX extension kx/src/domain/spatial3d.k. World space is right-handed, Y up. Leave geometry in the render world, outside the 20-value recording. When editing a network mode keep the two input masks independent. Bit 10 indicates a two-player tick, bits 0–4 are the host and bits 5–9 the guest. Check the single-player route and a two-peer replay. On Apple silicon the guest compiler must reserve x18.
