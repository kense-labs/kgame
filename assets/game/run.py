#!/usr/bin/env python3
"""Build or serve a KX game. Only KRun may execute the Linux guest."""
import argparse
import hashlib
import json
import os
import platform
import shutil
import subprocess
import sys
import tempfile
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

ROOT = Path(__file__).resolve().parent
ARCHES = ("aarch64", "x86_64")
MODES = ("tide", "orbit", "sprout", "duel", "frontier")
GENRES = """
fighting open-world management-sim card-game strategy
role-playing casual puzzle action-adventure platformer
action-rpg massively-multiplayer sandbox survival roguelike
stealth grand-strategy real-time-strategy tactical-rpg tower-defense
deck-builder auto-battler board-game logistics city-builder
farming life-sim pet-care idle physics-sim
driving-sim flight-sim rhythm party match-three
merge box-puzzle maze word-game endless-runner
racing sports football basketball interactive-fiction
visual-novel horror mystery first-person-shooter third-person-shooter
bullet-hell twin-stick-shooter battle-arena battle-royale co-op
puzzle-adventure educational virtual-reality augmented-reality team-challenge
""".split()
MODES += tuple(f"{d}d-{slug}" for slug in GENRES for d in (2, 3))
# A legal first input that changes a gameplay field, not just the clock or button latch.
PROBES = (10, 4, 4, 16, 16, 16, 16, 16, 2, 18, 16, 16, 16, 2, 16, 8, 4, 4, 2, 4,
          16, 4, 16, 1, 16, 16, 16, 1, 16, 2, 5, 6, 4, 16, 2, 4, 4, 2, 16, 16,
          2, 2, 2, 16, 16, 2, 4, 4, 8, 1, 1, 21, 16, 2, 1, 2, 2, 1, 16, 16)
STATE_LENGTH = {"duel": 13, "frontier": 11}
KX_FILES = ("src/application/app.k", "src/domain/ecs.k", "src/domain/spatial.k")
HZ = 20
# knix defaults to a 64 MiB mapping arena on Linux and Windows. The starter
# reserves 17 K data stacks. Give each 1 MiB plus a protected 64 KiB gap.
GUEST_CFLAGS = ("-static", "-fPIE", "-O2", "-s", "-DK_STACK_RESERVE=1048576", "-DK_STACK_GAP=65536")
# knix runs Linux ARM instructions directly on Apple silicon. XNU may clear
# x18 on a context switch. Reserve it for the entire guest, including musl.
GUEST_ARM_FLAGS = ("-mcpu=generic+reserve_x18",)


def host_arch():
    name = platform.machine().lower()
    if name in ("arm64", "aarch64"):
        return "aarch64"
    if name in ("amd64", "x86_64"):
        return "x86_64"
    raise RuntimeError("KRun requires an ARM64 or x86-64 host.")


def tool(name):
    override = os.environ.get(name.upper())
    if override:
        path = shutil.which(os.path.expanduser(override))
        if not path:
            raise RuntimeError(f"Check {name.upper()}. The selected executable is unavailable.")
        return path
    home = Path.home()
    for directory in (home / ".local/bin", home / ".klang/current", Path("/opt/homebrew/bin"),
                      Path("/usr/local/bin"), Path("/usr/bin")):
        path = shutil.which(name, path=str(directory))
        if path:
            return path
    path = shutil.which(name)
    if path:
        return path
    links = {"k": "https://github.com/kense-labs/klang",
             "zig": "https://ziglang.org/download/",
             "krun": "https://github.com/kense-labs/krun/releases"}
    raise RuntimeError(f"缺少 {name}。请安装后将 {name.upper()} 设为可执行文件路径。"
                       f"\nInstall {name} and set {name.upper()} to the executable. {links[name]}")


def checked(argv, cwd=ROOT, timeout=8):
    command = list(map(str, argv))
    try:
        result = subprocess.run(command, cwd=cwd, stdin=subprocess.DEVNULL, capture_output=True, timeout=timeout)
    except subprocess.TimeoutExpired as exc:
        raise RuntimeError(f"{Path(argv[0]).name} timed out.") from exc
    if result.returncode:
        detail = (result.stderr or result.stdout)[:1500].decode("utf-8", "replace")
        raise RuntimeError(f"{Path(argv[0]).name} exited with {result.returncode}. {detail}")
    return result.stdout


def sources():
    dirs = [Path(os.environ["KX_HOME"]).expanduser()] if os.environ.get("KX_HOME") else [
        ROOT / "kx", ROOT.parent / "kx"]
    for folder in dirs:
        if all((folder / k).is_file() for k in KX_FILES):
            files = {"game.k": (ROOT / "game.k").read_bytes(),
                     **{name: (folder / name).read_bytes() for name in KX_FILES}}
            if (ROOT / "genres").is_dir():
                for name in ("first", "middle", "last"):
                    key = f"genres/{name}.k"
                    files[key] = (ROOT / key).read_bytes()
            if (ROOT / "genres/world.k").is_file():
                files["genres/world.k"] = (ROOT / "genres/world.k").read_bytes()
                key = "src/domain/spatial3d.k"
                source = ROOT / "kx" / key
                if not source.is_file():
                    source = ROOT.parent / "kx" / key
                files[key] = source.read_bytes()
            return files
    raise RuntimeError("找不到 KX。请设置 KX_HOME 指向 KX 源码目录。\nSet KX_HOME to a KX checkout.")


def fingerprint(files):
    # Invalidate old guests when the runtime build options change, too.
    digest = hashlib.sha256(b"\0".join(flag.encode() for flag in GUEST_CFLAGS + GUEST_ARM_FLAGS) + b"\0")
    for path, data in sorted(files.items()):
        digest.update(path.encode() + b"\0" + hashlib.sha256(data).digest())
    return digest.hexdigest()


def binary_digest(path, arch):
    data = path.read_bytes()
    machine = 183 if arch == "aarch64" else 62
    if data[:6] != b"\x7fELF\x02\x01" or int.from_bytes(data[18:20], "little") != machine:
        raise RuntimeError(f"Invalid {arch} Linux ELF in {path}")
    return hashlib.sha256(data).hexdigest()


def build(files, arches, dest):
    compiler, zig = tool("k"), tool("zig")
    dest.mkdir(parents=True, exist_ok=True)
    manifest = {"sources": fingerprint(files), "binaries": {}}
    with tempfile.TemporaryDirectory(prefix="kgame-") as tmp:
        stage = Path(tmp)
        for path, data in files.items():
            (stage / path).parent.mkdir(parents=True, exist_ok=True)
            (stage / path).write_bytes(data)
        checked([compiler, "--standalone", "-O2", "-o", "game.c", "game.k"], stage, 120)
        for arch in arches:
            name = f"game-{arch}"
            flags = GUEST_CFLAGS + (GUEST_ARM_FLAGS if arch == "aarch64" else ())
            checked([zig, "cc", "-target", f"{arch}-linux-musl", *flags,
                     f"-ffile-prefix-map={stage}=.", "game.c", "-o", name], stage, 300)
            manifest["binaries"][arch] = binary_digest(stage / name, arch)
            shutil.copyfile(stage / name, dest / name)
            print(f"KX {arch} → {dest / name}", file=sys.stderr)
    (dest / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")


def guest(arch, scratch=None):
    files = sources()
    signature = fingerprint(files)
    cache = ROOT / "build" / arch
    for folder in (ROOT / "prebuilt", cache):
        try:
            manifest = json.loads((folder / "manifest.json").read_text(encoding="utf-8"))
            path = folder / f"game-{arch}"
            if manifest["sources"] == signature and binary_digest(path, arch) == manifest["binaries"][arch]:
                return path
        except (OSError, KeyError, TypeError, ValueError, RuntimeError):
            continue
    print("游戏源码已更改或没有匹配的预编译程序，正在通过 K 和 Zig 编译。"
          "\nBuilding changed or missing guest with K and Zig.", file=sys.stderr)
    destination = scratch if scratch is not None else cache
    build(files, (arch,), destination)
    return destination / f"game-{arch}"


def config(path):
    value = json.loads(path.read_text(encoding="utf-8"))
    if not isinstance(value, dict) or value.get("mode") not in MODES:
        raise ValueError("game.json mode must be " + " / ".join(MODES) + ".")
    if type(value.get("seconds")) is not int or not 10 <= value["seconds"] <= 600:
        raise ValueError("game.json seconds must be an integer from 10 to 600.")
    if any(not isinstance(value.get(k), str) or not value[k].strip() for k in ("title", "tagline")):
        raise ValueError("game.json requires title and tagline.")
    return {key: value[key] for key in ("mode", "seconds", "title", "tagline")}


class Game:
    def __init__(self, krun, path, settings):
        self.command = [krun, "run", "--", str(path)]
        self.settings = settings
        self.mode = MODES.index(settings["mode"])
        self.state_length = 20 if self.mode >= 5 else STATE_LENGTH.get(settings["mode"], 9)
        self.limit = settings["seconds"] * HZ
        self.lock = threading.Lock()
        self.initial = self.frame([], 0, 0)
        self.scene = self.initial

    def frame(self, previous, mask, steps):
        values = [self.mode, self.limit, mask, steps] + previous
        payload = ",".join(map(str, values))
        try:
            scene = json.loads(checked([*self.command, payload], timeout=5))
        except (ValueError, RuntimeError) as exc:
            raise RuntimeError(f"KRun 未返回有效游戏帧。Run krun doctor and check KRUN_KNIX_BIN. {exc}") from exc
        if (not isinstance(scene, dict) or not isinstance(scene.get("state"), list)
                or len(scene["state"]) != self.state_length or any(type(x) is not int for x in scene["state"])
                or scene.get("end") not in (0, 1, 2) or not isinstance(scene.get("objects"), list)
                or not isinstance(scene.get("goal"), list)):
            raise RuntimeError("Invalid KRun game snapshot.")
        return scene

    def advance(self, mask, steps):
        # Commit only a complete guest result. A failed call leaves the previous frame intact.
        with self.lock:
            if steps == 0:
                self.scene = self.initial
            elif self.scene["end"] == 0:
                self.scene = self.frame(self.scene["state"], mask, steps)
            return self.scene


def regression(game):
    """Compare two real input runs, then exercise the final tick without waiting for the clock."""
    first = game.initial
    if first["state"][0] != 0 or first["end"] != 0:
        raise RuntimeError("初始状态异常 / invalid starting state")
    forward = game.settings["mode"] == "frontier"
    move = PROBES[(game.mode-5)//2] if game.mode >= 5 else (4 if forward else 2)
    inputs = ((move, 4), (0, 1)) if game.mode >= 5 else ((move, 3), (move | 16, 2), (0, 1), (1, 2))
    idle = game.frame(first["state"], 0, inputs[0][1])["state"]

    def replay():
        frames = []
        tick = 0
        for mask, steps in inputs:
            frame = game.advance(mask, steps)
            tick += steps
            if frame["state"][0] != tick or frame["end"] != 0:
                raise RuntimeError(f"第 {tick} 步模拟异常 / unexpected state at tick {tick}")
            frames.append(frame)
        return frames

    baseline = replay()
    moved = baseline[0]["state"]
    if game.mode >= 5:
        if moved[1:19] == idle[1:19]:
            raise RuntimeError("Genre action had no effect")
    elif moved[1:3] == idle[1:3] or moved[1:3] == first["state"][1:3]:
        raise RuntimeError("移动输入无效 / movement input had no effect")
    if game.advance(0, 0) != first or game.frame([], 0, 0) != first:
        raise RuntimeError("重开状态不一致 / restart mismatch")
    if replay() != baseline:
        raise RuntimeError("相同输入回放不一致 / replay mismatch")

    ending = game.scene["state"].copy()
    ending[0] = game.limit - 1
    final = game.frame(ending, 0, 3)
    if final["end"] != 2 or final["state"][0] != game.limit:
        raise RuntimeError("超时未正确判负 / incorrect timeout result")


def run_regression(path):
    mode = path.name
    try:
        settings = config(path)
        mode = settings["mode"]
        arch = host_arch()
        # Never update the project's build cache during unattended testing.
        with tempfile.TemporaryDirectory(prefix="kgame-test-") as tmp:
            regression(Game(tool("krun"), guest(arch, Path(tmp)), settings))
    except (OSError, ValueError, RuntimeError) as exc:
        cause = " ".join(str(exc).split())[:260]
        raise RuntimeError(f"FAIL {mode} 游戏回归失败 / regression failed — {cause}") from exc
    print(f"PASS KX / KRun {arch} {mode} regression | movement, restart, replay, timeout")


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def reply(self, code, body, mime="application/json"):
        if not isinstance(body, bytes):
            body = json.dumps(body, ensure_ascii=False).encode()
        self.send_response(code)
        self.send_header("Content-Type", mime + "; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Cross-Origin-Resource-Policy", "same-origin")
        self.end_headers()
        self.wfile.write(body)

    def local(self):
        host = self.headers.get("Host")
        ports = (f"127.0.0.1:{self.server.server_port}", f"localhost:{self.server.server_port}")
        return host in ports and self.headers.get("Origin") in (None, "http://" + host)

    def do_GET(self):
        if not self.local():
            return self.reply(403, {})
        if self.path == "/":
            return self.reply(200, self.server.page, "text/html")
        if self.path == "/game":
            game = self.server.game
            return self.reply(200, {"config": game.settings, "scene": game.initial, "hz": HZ})
        self.reply(404, {})

    def do_POST(self):
        if not self.local() or self.path != "/step":
            return self.reply(403, {})
        try:
            size = int(self.headers.get("Content-Length", "0"))
            if not 0 < size <= 32 or self.headers.get_content_type() != "application/json":
                raise ValueError
            event = json.loads(self.rfile.read(size))
            if not isinstance(event, list) or len(event) != 2 or any(type(x) is not int for x in event):
                raise ValueError
            mask, steps = event
            if not 0 <= mask < 32 or not 0 <= steps <= 4:
                raise ValueError
        except (ValueError, TypeError):
            return self.reply(400, {})
        try:
            self.reply(200, self.server.game.advance(mask, steps))
        except (RuntimeError, OSError) as exc:
            print(exc, file=sys.stderr)
            self.reply(503, {"error": "KRun unavailable"})


def main():
    args = argparse.ArgumentParser(description=__doc__)
    args.add_argument("--game", type=Path, default=ROOT / "game.json", help="JSON configuration")
    action = args.add_mutually_exclusive_group()
    action.add_argument("--check", action="store_true", help="exercise the guest without serving")
    action.add_argument("--regression", action="store_true", help="verify movement, restart, replay and timeout")
    action.add_argument("--pack", action="store_true", help="build both Linux guest architectures")
    args.add_argument("--output", type=Path, default=ROOT / "prebuilt", help="--pack destination")
    args.add_argument("--port", type=int, help="serve the optional loopback export (0 selects a free port)")
    action.add_argument("--open", action="store_true", help="launch the installed native kgame player")
    opt = args.parse_args()
    if opt.pack:
        build(sources(), ARCHES, opt.output)
        return
    if opt.regression:
        run_regression(opt.game)
        return
    if opt.open or (not opt.check and opt.port is None):
        if opt.game.resolve() != (ROOT / "game.json").resolve():
            args.error("The native player reads game.json in the project folder.")
        for root in (Path("/Applications"), Path.home() / "Applications"):
            for name in ("kgame.app", "Kgame.app"):
                player = root / name / "Contents/Helpers/kgame-player"
                if player.is_file() and os.access(player, os.X_OK):
                    os.execv(player, [str(player), str(ROOT)])
        raise RuntimeError("Install kgame 0.4.4 or later on macOS to play. Use --check for a headless KRun test.")
    settings = config(opt.game)
    arch = host_arch()
    game = Game(tool("krun"), guest(arch), settings)
    if opt.check and game.mode >= 5:
        action = game.advance(PROBES[(game.mode-5)//2], 4)["state"]
        if action[0] != 4 or action[1:19] == game.frame(game.initial["state"], 0, 4)["state"][1:19]:
            raise RuntimeError("KX genre action had no effect.")
        print(f"PASS KX / KRun {arch} {settings['mode']}")
        return
    if opt.check:
        forward = settings["mode"] == "frontier"
        moved = game.advance(4 if forward else 2, 1)["state"]
        advanced = moved[2] < game.initial["state"][2] if forward else moved[1] > game.initial["state"][1]
        if moved[0] != 1 or not advanced:
            raise RuntimeError("KX physics failed to advance.")
        print(f"PASS KX / KRun {arch} {settings['mode']}")
        return
    if game.mode >= 5:
        args.error("Genre prototypes use the native player. Use --open, --check or --regression.")
    if not 0 <= opt.port <= 65535:
        args.error("port must be in the range 0..65535")
    with ThreadingHTTPServer(("127.0.0.1", opt.port), Handler) as server:
        server.game = game
        server.page = (ROOT / "index.html").read_bytes()
        url = f"http://127.0.0.1:{server.server_port}/"
        print(url, flush=True)
        server.serve_forever()


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        pass
    except (OSError, ValueError, RuntimeError) as error:
        sys.exit(str(error))
