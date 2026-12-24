"""Drive the real editor Play command and observe Ruby physics across saves."""
import json
from pathlib import Path
import shutil
from statistics import median
import subprocess
import tempfile
from time import monotonic, sleep

from tools.project import build, copy_project

class ReloadSession:
    def __init__(self, root, editor):
        self.root = root
        self.editor = editor
        project = root / "demo"
        self.state = project / ".godot"
        self.player = project / "platform_player.rb"
        self.original = self.player.read_text()
        self.helper = project / "lib/movement.rb"
        self.library = next((project / "addons/godot_spinel").glob("libgame.*"))
        self.host = self.library.with_name("libspinel" + self.library.suffix)
        self.stamp = self.host.stat().st_mtime_ns
        self.report = self.state / "report"
        self.rows = []
        self.latencies = []

    def main(self):
        self.wait(self.report.exists, 20)
        with self.report.open() as self.stream:
            self.check_startup()
            self.check_gameplay_edits()
            self.check_failed_build()
            self.check_rapid_saves()
            self.check_repeated_saves()
            self.edit("Godot editor save", self.state / "save", self.faster, 360, 540)
        self.verify_session()

    def check_startup(self):
        # PID, scene ID, physics tick, default, horizontal and vertical velocity, x, gap.
        self.until(lambda row: row[2] == 20)
        self.pid = self.rows[0][0]
        assert self.rows[-1][3:5] == [360, 360]

    @property
    def faster(self):
        return self.original.replace("* speed", "* speed * 1.5")

    def check_gameplay_edits(self):
        self.edit("Movement", self.player, self.faster, 360, 540)
        higher = self.faster.replace("-jump_force", "-jump_force * 1.25")
        self.edit("Jump", self.player, higher, 360, 540, 950)
        self.edit("Default", self.player, higher.replace("360.0", "400.0"), 400, 600, 950)
        use_helper = self.original.replace("* speed", "* Movement.distance(1.0)")
        self.edit("Use helper", self.player, use_helper, 360, 120)
        self.edit("Helper only", self.helper, self.helper.read_text().replace("120.0", "200.0"), 360, 200)

    def check_failed_build(self):
        previous = self.library.read_bytes()
        old = self.rows[-1]
        self.player.write_text(self.original.replace("motion = velocity", "motion = )"))
        self.wait(lambda: (self.state / "error").exists())
        assert "platform_player.rb:" in (self.state / "error").read_text()
        self.until(lambda r: r[2] >= old[2] + 60)
        assert self.rows[-1][1] == old[1] and self.rows[-1][6] != old[6] and self.rows[-1][4] == 200
        assert self.library.read_bytes() == previous
        self.edit("Recovery", self.player, self.original, 360, 360)

    def check_rapid_saves(self):
        flags = self.root / "build/flags"
        before = flags.stat().st_mtime_ns
        self.player.write_text(self.original.replace("360.0", "500.0"))
        self.wait(lambda: flags.exists() and flags.stat().st_mtime_ns != before)
        for value in range(501, 506):
            self.player.write_text(self.original.replace("360.0", f"{value}.0"))
            sleep(.015)
        self.edit("Latest save", self.player, self.original.replace("360.0", "510.0"), 510, 510)

    def check_repeated_saves(self):
        for i in range(12):
            value = 350 + i
            self.edit(f"Repeat {i}", self.player, self.original.replace("360.0", f"{value}.0"), value, value)

    def verify_session(self):
        assert {r[0] for r in self.rows} == {self.pid}
        assert len({r[1] for r in self.rows}) == len(self.latencies) + 1
        assert self.host.stat().st_mtime_ns == self.stamp
        assert not list(self.host.parent.glob(".spinel-*"))
        ordinary = self.latencies[:6] + self.latencies[7:]
        print(f"Results: {len(self.latencies)} reloads, PID {self.pid}, median {median(ordinary):.0f} ms, "
              f"max {max(ordinary):.0f} ms, longest physics gap {max(r[7] for r in self.rows[1:])} ms")

    def edit(self, label, path, content, speed, velocity, jump=760):
        old = self.rows[-1][1]
        start = len(self.rows)
        saved = monotonic()
        path.write_text(content)
        self.until(lambda r: r[1] != old)
        elapsed = (monotonic() - saved) * 1000
        self.latencies.append(elapsed)
        moving = self.rows[start:-1]
        assert len(moving) >= 10 and len({r[6] for r in moving}) > 5
        scene = self.rows[-1][1]
        self.until(lambda r: r[2] == 20)
        assert all(r[1] == scene for r in self.rows[-20:])
        assert self.rows[-1][3:5] == [speed, velocity], self.rows[-1]
        assert abs(min(r[5] for r in self.rows[-20:]) + jump) < 2, self.rows[-6:]
        rss = int(subprocess.check_output(["ps", "-o", "rss=", "-p", str(self.pid)]))
        print(f"{label}: {elapsed:.0f} ms, {len(moving)} old physics ticks, {rss} KiB", flush=True)

    def until(self, condition):
        def matching_row():
            for line in self.stream:
                row = json.loads(line)
                self.rows.append(row)
                if condition(row):
                    return True
            return False

        self.wait(matching_row)

    def wait(self, condition, timeout=8):
        deadline = monotonic() + timeout
        while not condition():
            assert self.editor.poll() is None and monotonic() < deadline, self.rows[-2:]
            sleep(.005)

def check(root):
    project = copy_project(root, fixtures=True)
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
            ReloadSession(root, editor).main()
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
