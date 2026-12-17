#!/usr/bin/env python3
"""Exercise generated Kgame projects. Requires a real KRun installation.
python3 tests/game_templates.py [--prebuilt path/to/prebuilt]
Without --prebuilt the test compiles the native-architecture guest with K and Zig.
"""
import argparse
import importlib.util
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path
from urllib.error import HTTPError
from urllib.request import Request, urlopen
from unittest.mock import patch

ASSETS = Path(__file__).resolve().parents[1] / "assets/game"
# Held mask and number of ticks. Each trace starts from a new game and
# wins a round without editing the score or world state.
TRACES = {
    "tide": [(2,16),(4,17),(2,30),(8,5),(4,22),(1,33),(2,64),(8,31)],
    "orbit": [(2,14),(18,10),(6,14),(10,8),(2,2),(6,4),(22,2),(18,6),(10,12),(9,8),
              (24,16),(5,4),(1,2),(9,4),(1,2),(5,4),(1,2),(9,4),(1,2),(5,2),
              (21,2),(17,14),(5,22),(20,2)],
    "sprout": [(18,1),(2,13),(0,7)] + [(18,1),(2,17),(0,3)] * 4,
    "duel": [(2,20),(8,42),(18,150)],
    "frontier": [(4,68),(1,8),(4,104),(2,24),(4,143),(2,16),(4,139),(2,16),(4,143)],
}


def hold(game, mask, ticks):
    while ticks > 0 and not game.scene["end"]:
        step = min(ticks, 4)
        game.advance(mask, step)
        ticks -= step
    return game.scene["state"]


def duel_checks(game):
    start = game.initial["state"]
    assert game.frame(start, 4, 3)["state"][2] < start[2]
    assert game.frame(start, 16, 4)["state"][5] == 0, "a distant swing must miss"
    game.advance(0, 0)
    hold(game, 2, 20)
    telegraph = hold(game, 8, 8)
    assert telegraph[11] == 1
    guarded = game.frame(telegraph, 8, 4)["state"]
    unguarded = game.frame(telegraph, 0, 4)["state"]
    assert guarded[10] == 5 and guarded[6] == 5
    assert unguarded[10] == 4 and unguarded[6] == 4
    game.advance(0, 0)
    assert hold(game, 0, 210)[6] == 0 and game.scene["end"] == 2


def frontier_checks(game):
    start = game.initial["state"]
    assert game.frame(start, 16, 3)["state"][8] > start[8]
    game.advance(0, 0)
    rock = hold(game, 4, 110)
    assert rock[2] == 1470 + 165 + 30 and rock[4] == 0, "rock must stop the explorer"
    assert rock[8] != start[8] and rock[5] == 1
    assert hold(game, 8, 30)[5] == 1, "revisiting a landmark should not score twice"
    game.advance(0, 0)
    hold(game, 2, 16)
    assert hold(game, 4, 70)[10] == 8, "the eastern landmark can be the first discovery"


def check_crash(runtime):
    command = ["krun", "run", "--", "guest", "snapshot"]
    crash = subprocess.CompletedProcess(command, 139, b"", b"")
    with patch.object(subprocess, "run", return_value=crash) as run:
        try:
            runtime.checked(command)
            raise AssertionError("KRun failure ignored")
        except RuntimeError as exc:
            assert "139" in str(exc) and run.call_count == 1
    print("PASS silent guest crash surfaces on the first request")


def stress_guest(runtime, krun, binary, launches):
    # Repeated identical card-game starts reproduced an intermittent ARM64
    # crash. Also compare bytes to catch register corruption without a crash.
    mode = runtime.MODES.index("3d-card-game")
    command = [krun, "run", "--", binary, f"{mode},2400,0,0"]
    expected = runtime.checked(command, timeout=5)
    assert json.loads(expected)["state"][0] == 0
    for i in range(1, launches):
        if sys.platform == "darwin" and i % 100 == 0:
            deadline = time.monotonic() + 90
            while subprocess.check_output(["/usr/sbin/sysctl", "-n", "kern.memorystatus_vm_pressure_level"]).strip() != b"1":
                if time.monotonic() >= deadline:
                    raise RuntimeError(f"Memory pressure persisted after {i} launches")
                time.sleep(2)
        result = runtime.checked(command, timeout=5)
        if result != expected:
            raise AssertionError(f"snapshot changed on KRun launch {i + 1}")
    print(f"PASS {launches} serial KRun launches, byte-identical frames")


def exercise(game, mode):
    first = game.initial
    lives = 5 if mode == "duel" else 3
    assert first["state"][0] == 0 and first["state"][5:7] == [0, lives]
    assert game.advance(2, 4) == game.frame(first["state"], 2, 4)
    if mode == "tide":
        for _ in range(6):
            game.advance(2, 4)
        assert game.scene["state"][1] == 287, "KX should stop the boat at a reef"
    if mode == "orbit":
        prev = game.scene["state"]
        assert game.frame(prev, 16, 1)["state"][3] < game.frame(prev, 0, 1)["state"][3]
    if mode == "sprout":
        assert game.frame(first["state"], 16, 2)["state"][2] < first["state"][2]
    if mode == "duel":
        duel_checks(game)
    if mode == "frontier":
        frontier_checks(game)

    assert game.advance(0, 0) == first
    for mask, count in TRACES[mode]:
        hold(game, mask, count)
    final = game.scene
    assert final["end"] == 1 and final["state"][5] == 5, (mode, final)
    if mode == "frontier":
        assert final["state"][10] == 31
        assert [obj[4] for obj in final["objects"] if obj[0] == 2] == [1] * 5
    assert game.advance(1, 4) == final, "completed rounds must stop"
    assert game.advance(0, 0) == first
    ending = first["state"].copy()
    ending[0] = game.limit - 1
    assert game.frame(ending, 0, 3)["end"] == 2
    # Never invoke the guest as a native process if the runtime disappears.
    previous = game.command[0]
    game.command[0] = str(Path(previous).with_name("missing-krun-for-test"))
    try:
        game.advance(2, 1)
        raise AssertionError("unexpected host fallback")
    except FileNotFoundError:
        assert game.scene == first
    finally:
        game.command[0] = previous
    print(f"PASS {mode} / movement, clear in {final['state'][0]} ticks, loss, restart and runtime failure")


def http_test(project, game, mode):
    env = dict(os.environ, K=str(project/"absent-k"), ZIG=str(project/"absent-zig"))
    # A valid prebuilt or cache must work even when the compilers are absent.
    command = [sys.executable, "-I", "run.py"]
    subprocess.run(command+["--check"], cwd=project, env=env, check=True, timeout=25)
    # Exercise both the standalone CLI and the desktop automation's embedded launcher.
    def project_files():
        return {p: p.stat().st_mtime_ns for p in project.rglob("*")}
    before = project_files()
    embedded = '__file__="run.py"\n' + (project/"run.py").read_text(encoding="utf-8")
    for invoke in (command, [sys.executable, "-I", "-c", embedded]):
        result = subprocess.run(invoke+["--regression"], cwd=project, env=env, timeout=45,
                                check=True, stdout=subprocess.PIPE)
        assert f"{mode} regression".encode() in result.stdout
    assert project_files() == before, "regression changed the project"
    failed = subprocess.run(command+["--regression"], cwd=project, timeout=10, capture_output=True,
                            env=dict(env, KRUN=str(project/"absent-krun")))
    assert failed.returncode and f"FAIL {mode} ".encode() in failed.stderr and b"KRUN" in failed.stderr
    print(f"PASS {mode} / standalone and embedded regression, read-only, missing runtime")
    server = subprocess.Popen(command+["--port", "0"], cwd=project, stdout=subprocess.PIPE,
                              text=True, env=env)
    try:
        url = server.stdout.readline().strip()
        assert url.startswith("http://127.0.0.1:") and url.endswith("/"), url
        with urlopen(url, timeout=5) as response:
            assert response.read() == (project/"index.html").read_bytes()
        with urlopen(url+"game", timeout=5) as response:
            state = json.load(response)
            assert state["scene"] == game.initial and state["config"]["mode"] == mode
        def post(values):
            req = Request(url+"step", data=json.dumps(values).encode(),
                          headers={"Content-Type": "application/json"})
            with urlopen(req, timeout=8) as response:
                return json.load(response)
        for invalid in ([0,5], [-1,2], [True,1], [1,1,99], [32,1]):
            try:
                post(invalid)
                raise AssertionError("invalid input accepted")
            except HTTPError as exc:
                assert exc.code == 400
        assert post([2,3]) == game.frame(game.initial["state"], 2, 3)
        assert post([0,0]) == game.initial
    finally:
        server.terminate()
        server.wait(timeout=5)
    print(f"PASS {mode} / standalone server and input protocol")


def main():
    args = argparse.ArgumentParser(description=__doc__)
    args.add_argument("--prebuilt", type=Path)
    args.add_argument("--stress", type=int, default=0, metavar="LAUNCHES",
                      help="also repeat a single guest startup serially, e.g. 12500")
    opt = args.parse_args()
    os.environ.pop("KX_HOME", None)
    with tempfile.TemporaryDirectory(prefix="kgame templates ") as tmp:
        project = Path(tmp)
        for name in ("game.k", "run.py", "index.html"):
            shutil.copyfile(ASSETS/name, project/name)
        shutil.copytree(ASSETS/"kx", project/"kx")
        shutil.copytree(ASSETS/"genres", project/"genres")
        if opt.prebuilt:
            shutil.copytree(opt.prebuilt, project/"prebuilt")
        spec = importlib.util.spec_from_file_location("game_runtime", project/"run.py")
        runtime = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(runtime)
        assert tuple(TRACES) == runtime.MODES[:5]
        check_crash(runtime)
        krun = runtime.tool("krun")
        arch = runtime.host_arch()
        if opt.prebuilt:
            files = runtime.sources()
            manifest = json.loads((project/"prebuilt/manifest.json").read_text())
            assert runtime.fingerprint(files) == manifest["sources"]
            for architecture in runtime.ARCHES:
                path = project/"prebuilt"/f"game-{architecture}"
                assert runtime.binary_digest(path, architecture) == manifest["binaries"][architecture]
            print("PASS both prebuilt ELF architectures and source manifest")
        binary = runtime.guest(arch)
        if opt.stress > 0:
            stress_guest(runtime, krun, binary, opt.stress)
        for mode in TRACES:
            shutil.copyfile(ASSETS/f"{mode}.json", project/"game.json")
            game = runtime.Game(krun, binary, runtime.config(project/"game.json"))
            exercise(game, mode)
            http_test(project, game, mode)
        with (project/"game.k").open("a") as src:
            src.write("\n// changed gameplay source\n")
        os.environ["K"] = str(project/"absent-compiler")
        try:
            runtime.guest(arch)
            raise AssertionError("stale prebuilt executed after source change")
        except RuntimeError as exc:
            assert "Check K" in str(exc)
        print("PASS modified game sources invalidate the guest")


if __name__ == "__main__":
    main()
