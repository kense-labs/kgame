# Kgame project

Keep the authoritative simulation in game.k with the included KX modules. Use fixed steps, bounded storage and repeatable input. Run Linux guests only with KRun and knix. Never silently replace KRun with a host build or move game decisions into JavaScript. Keep game.json, the guest protocol and the client in sync.

Use index.html for rendering, accessibility and keyboard or touch controls. Keep restart, pause and focus loss reliable. Use original or licensed assets. Preserve unrelated user edits.

Run `python3 run.py --check` after changing gameplay. Run `python3 run.py --port 0 --open` for a local playtest. Check each supported host separately and state any test gaps. Do not publish or open network access on the user's behalf without authorization.
