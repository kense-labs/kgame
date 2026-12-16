# kgame project

Keep gameplay in game.k with the included KX modules. Use fixed steps, bounded storage and repeatable input. Run the Linux guest exclusively through KRun and knix. Preserve unrelated user changes and use original or licensed assets.

Play in kgame opens an independent native window on macOS. Keep game.json and the guest's state, goal, objects and end fields compatible with the selected mode. Editing index.html affects only the optional web export. Never require a server, browser or WebView for native play.

Run `python3 run.py --check` and `python3 run.py --regression` after changing gameplay. Test start, movement, pause, focus loss, restart and closing the native window. Check each supported host separately and state any test gaps. Do not publish or open network access on the user's behalf without authorization.
