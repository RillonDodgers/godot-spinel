"""Drive the real editor Play command and observe Ruby physics across saves."""
import json
from pathlib import Path
import shutil
from statistics import median
import subprocess
import tempfile
from time import monotonic, sleep

from check_iteration import build, copy_project


def exercise(root, editor):
    project = root / "demo"
    state = project / ".godot"
    player = project / "platform_player.rb"
    original = player.read_text()
    helper = project / "lib/movement.rb"
    library = next((project / "addons/godot_spinel").glob("libgame.*"))
    host = library.with_name("libspinel" + library.suffix)
    stamp = host.stat().st_mtime_ns
    report = state / "report"
    rows = []
    latencies = []
    rss = []

    def wait(condition, timeout=8):
        deadline = monotonic() + timeout
        while not condition():
            assert editor.poll() is None and monotonic() < deadline, rows[-2:]
            sleep(.005)

    wait(lambda: report.exists(), 20)
    with report.open() as stream:
        def read():
            line = stream.readline()
            if line:
                rows.append(json.loads(line))
            return bool(line)

        def until(condition):
            def ready():
                while read():
                    if condition(rows[-1]):
                        return True
                return False
            wait(ready)

        # PID, scene ID, physics tick, default, horizontal and vertical velocity, x, gap.
        until(lambda r: r[2] == 20)
        pid = rows[0][0]
        assert rows[-1][3:5] == [360, 360]

        def edit(label, path, content, speed, velocity, jump=760):
            old = rows[-1][1]
            start = len(rows)
            saved = monotonic()
            path.write_text(content)
            until(lambda r: r[1] != old)
            elapsed = (monotonic() - saved) * 1000
            latencies.append(elapsed)
            moving = rows[start:-1]
            assert len(moving) >= 10 and len({r[6] for r in moving}) > 5
            scene = rows[-1][1]
            until(lambda r: r[2] == 20)
            assert all(r[1] == scene for r in rows[-20:])
            assert rows[-1][3:5] == [speed, velocity], rows[-1]
            assert abs(min(r[5] for r in rows[-20:]) + jump) < 2, rows[-6:]
            rss.append(int(subprocess.check_output(["ps", "-o", "rss=", "-p", str(pid)])))
            print(f"{label}: {elapsed:.0f} ms, {len(moving)} old physics ticks, {rss[-1]} KiB", flush=True)

        faster = original.replace("* speed", "* speed * 1.5")
        edit("Movement", player, faster, 360, 540)
        higher = faster.replace("-jump_force", "-jump_force * 1.25")
        edit("Jump", player, higher, 360, 540, 950)
        edit("Default", player, higher.replace("360.0", "400.0"), 400, 600, 950)
        use_helper = original.replace("* speed", "* Movement.distance(1.0)")
        edit("Use helper", player, use_helper, 360, 120)
        edit("Helper only", helper, helper.read_text().replace("120.0", "200.0"), 360, 200)

        previous = library.read_bytes()
        old = rows[-1]
        player.write_text(original.replace("motion = velocity", "motion = )"))
        wait(lambda: (state / "error").exists())
        assert "platform_player.rb:" in (state / "error").read_text()
        until(lambda r: r[2] >= old[2] + 60)
        assert rows[-1][1] == old[1] and rows[-1][6] != old[6] and rows[-1][4] == 200
        assert library.read_bytes() == previous
        edit("Recovery", player, original, 360, 360)

        flags = root / "build/flags"
        before = flags.stat().st_mtime_ns
        player.write_text(original.replace("360.0", "500.0"))
        wait(lambda: flags.exists() and flags.stat().st_mtime_ns != before)
        for value in range(501, 506):
            player.write_text(original.replace("360.0", f"{value}.0"))
            sleep(.015)
        edit("Latest save", player, original.replace("360.0", "510.0"), 510, 510)
        for i in range(12):
            value = 350 + i
            edit(f"Repeat {i}", player, original.replace("360.0", f"{value}.0"), value, value)
        edit("Godot editor save", state / "save", faster, 360, 540)
        assert {r[0] for r in rows} == {pid}
        assert len({r[1] for r in rows}) == len(latencies) + 1
        assert host.stat().st_mtime_ns == stamp
        assert not list(host.parent.glob(".spinel-*"))
        ordinary = latencies[:6] + latencies[7:]
        print(f"Results: {len(latencies)} reloads, PID {pid}, median {median(ordinary):.0f} ms, "
              f"max {max(ordinary):.0f} ms, longest physics gap {max(r[7] for r in rows[1:])} ms")


def check(root):
    project = copy_project(root)
    addon = project / "addons/godot_spinel"
    for name in ("observe.gd", "editor.gd"):
        shutil.copyfile(Path("tests/reload") / name, addon / name)
    config = addon / "plugin.cfg"
    config.write_text(config.read_text().replace("plugin.gd", "editor.gd"))
    with (project / "project.godot").open("a") as config:
        config.write('\n[autoload]\nObserver="*res://addons/godot_spinel/observe.gd"\n'
                     '\n[editor]\nrun/main_run_args="--headless"\n')
    build(root, "Initial")
    with (root / "editor.log").open("w+") as log:
        editor = subprocess.Popen(["mise", "exec", "--", "godot", "--headless", "--editor", "--path", project],
                                  stdout=log, stderr=subprocess.STDOUT)
        try:
            exercise(root, editor)
        finally:
            (project / ".godot/stop").touch()
            try:
                editor.wait(timeout=10)
            except subprocess.TimeoutExpired:
                editor.kill()
                editor.wait()
            log.seek(0)
            output = log.read()
            print("\n".join(line for line in output.splitlines() if "Spinel:" in line or "ERROR" in line))
        assert editor.returncode == 0 and "ERROR:" not in output
        assert "discarded superseded build" in output
        assert output.count("loaded generation") == 20
        print("PASS: automatic reload, failed build recovery, latest save, signals and GC")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as temp:
        check(Path(temp))
