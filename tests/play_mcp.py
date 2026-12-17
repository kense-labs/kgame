"""Run with python3 tests/play_mcp.py /path/to/Contents/Helpers/kgame-player."""
import json
from pathlib import Path
import select
import shutil
import subprocess
import sys
import tempfile


def request(number, method, **params):
    frame = dict(jsonrpc="2.0", method=method, params=params)
    if number is not None:
        frame["id"] = number
    return json.dumps(frame, ensure_ascii=False).encode() + b"\n"


def initialize(version="2024-11-05"):
    return request(1, "initialize", protocolVersion=version, capabilities={},
                   clientInfo={"name": "kgame-kar", "version": "test"}) + request(None, "notifications/initialized")


def call(number, name, **arguments):
    return request(number, "tools/call", name="kgame_" + name, arguments=arguments)


def payload(response, ok=True):
    result = response["result"]
    assert result["isError"] is not ok, result
    block, = result["content"]
    assert block["type"] == "text"
    report = json.loads(block["text"])
    assert report["ok"] is ok, report
    return report


def check(player, home):
    source = Path(__file__).resolve().parents[1] / "assets/game"
    game = home / "Game 测试"
    game.mkdir()
    config = game / "game.json"
    settings = json.loads((source / "tide.json").read_text())
    config.write_text(json.dumps(dict(settings, extra="private field"), ensure_ascii=False))
    env = dict(HOME=str(home), TMPDIR=str(home), PATH="/usr/bin:/bin",
               K=str(home / "no-compiler"), ZIG=str(home / "no-zig"))
    command = [player, "--mcp", game]

    def run(data):
        out = subprocess.run(command, input=data, capture_output=True, cwd=home, env=env, timeout=30, check=True)
        assert out.stdout.endswith(b"\n") and b"private field" not in out.stdout
        frames = [json.loads(line) for line in out.stdout.split(b"\n")[:-1]]
        assert all(frame["jsonrpc"] == "2.0" for frame in frames)
        return frames

    # One process per call, same handshake as Kgame's stdio client.
    hello, tools = run(initialize() + request(2, "tools/list"))
    assert hello["id"] == 1 and hello["result"]["protocolVersion"] == "2024-11-05"
    assert "tools" in hello["result"]["capabilities"] and tools["id"] == 2
    entries = {item["name"]: item for item in tools["result"]["tools"]}
    assert set(entries) == {"kgame_project", "kgame_audit", "kgame_replay"}
    assert all(t["annotations"]["readOnlyHint"] and not t["inputSchema"]["additionalProperties"]
               for t in entries.values())
    assert entries["kgame_replay"]["inputSchema"]["required"] == ["marker"]
    schema = entries["kgame_replay"]["inputSchema"]["properties"]["marker"]
    assert schema["properties"]["replay"]["properties"]["steps"]["maxItems"] == 60
    metadata = payload(run(initialize() + call(2, "project"))[1])
    assert all(metadata[key] == value for key, value in settings.items())
    assert metadata["ticksPerSecond"] == 20 and sorted(metadata["controls"].values()) == [1, 2, 4, 8, 16]

    # A live client receives answers before EOF. Replacing its selected project
    # with a different directory must never redirect a later request.
    with subprocess.Popen(command, cwd=home, env=env, stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE, bufsize=0) as client:
        def exchange(data):
            client.stdin.write(data)
            assert select.select([client.stdout], [], [], 4)[0], "no live response"
            return json.loads(client.stdout.readline())

        try:
            assert exchange(initialize("2025-06-18"))["result"]["protocolVersion"] == "2025-06-18"
            assert payload(exchange(call(2, "project")))["mode"] == "tide"
            old = game.rename(home / "original")
            game.mkdir()
            config.write_text(json.dumps(settings))
            payload(exchange(call(3, "project")), False)
            config.unlink()
            game.rmdir()
            old.rename(game)
        finally:
            client.stdin.close()
            client.wait(timeout=4)

    bad = run(initialize() + b"{\n" + b"X" * 70_000 + b"\n" + request(None, "notifications/cancelled")
              + request("ping", "ping") + request(2, "unknown") + call(3, "project", project="/")
              + call(4, "audit", script="run.py") + call(5, "replay", marker="/tmp/marker.json")
              + call(6, "other") + call(7, "replay", marker={}, path="/"))
    assert [r["id"] for r in bad] == [1, None, None, "ping", 2, 3, 4, 5, 6, 7]
    assert bad[1]["error"]["code"] == -32700 and bad[2]["error"]["code"] == -32600
    assert bad[3]["result"] == {} and bad[4]["error"]["code"] == -32601
    assert all(r["error"]["code"] == -32602 for r in bad[5:])

    original = config.read_bytes()
    for value in [True, 75.0, 601]:
        config.write_text(json.dumps(dict(settings, seconds=value)))
        payload(run(initialize() + call(2, "project"))[1], False)
    config.unlink()
    config.symlink_to(source / "tide.json")
    payload(run(initialize() + call(2, "project"))[1], False)
    config.unlink()
    config.write_bytes(original)

    # Exercise the actual bundled KRun guest. The project launcher is a tripwire.
    shutil.copytree(source / "kx", game / "kx")
    shutil.copyfile(source / "game.k", game / "game.k")
    shutil.copytree(source / "genres", game / "genres")
    (game / "run.py").write_text("from pathlib import Path\nPath(__file__).with_name('invoked').touch()\n")
    marker = dict(mode="tide", tick=4, seconds=75, score=0, life=3, x=120, y=430, mask=2,
                  trace="D", replay=dict(startState=[0, 80, 430, 0, 0, 0, 3, 0, 2],
                                         steps=[[2, 4]], endState=[4, 120, 430, 10, 0, 0, 3, 0, 0]))

    def files():
        return {path: path.read_bytes() for path in game.rglob("*") if path.is_file()}

    before = files()
    _, audit, replay, mismatch, decimal, huge, extra = run(
        initialize() + call(2, "audit") + call(3, "replay", marker=marker)
        + call(4, "replay", marker=dict(marker, seconds=77))
        + call(5, "replay", marker=dict(marker, tick=4.0))
        + call(6, "replay", marker=dict(marker, trace="x" * 8192))
        + call(7, "replay", marker=dict(marker, path="/tmp/another.json")))
    report = payload(audit)
    assert report["kind"] == "audit" and report["passed"] == report["total"] > 0, report
    assert payload(replay)["tick"] == 4 and payload(mismatch, False)["kind"] == "replay"
    assert payload(decimal, False)["checks"] == ["Recording"]
    assert huge["error"]["code"] == extra["error"]["code"] == -32602
    assert files() == before and not list(home.glob("kgame-*"))
    print("PASS local stdio MCP, bounded requests, project binding, KRun audit and replay")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="kgame-mcp-") as root:
        check(Path(sys.argv[1]).resolve(), Path(root).resolve())
