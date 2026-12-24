"""Exercise the Godot 4.8 editor export dialog and release CLI on Apple Silicon."""
from hashlib import sha256
from pathlib import Path
import shutil
import subprocess
import tempfile
from time import perf_counter

from tools.project import FIXTURES, build, copy_project

class MacExportCheck:
    def __init__(self, root, destination):
        self.root = root
        self.destination = destination
        self.project = copy_project(root)
        self.addon = self.project / "addons/godot_spinel"
        self.app = root / "Release.app"
        self.args = ("--export-release", "macOS", self.app)
        self.coin = self.project / "coin.rb"

    def main(self):
        self.build_editor_library()
        self.check_editor_export()
        self.check_cli_export()
        self.check_failed_export()
        self.check_recovery()
        self.check_relocated_app()

    def build_editor_library(self):
        build(self.root, "Start from an editor build")
        self.dev = (self.addon / "libgame.dylib").read_bytes()

    def check_editor_export(self):
        config = self.addon / "plugin.cfg"
        original = config.read_text()
        shutil.copyfile("tests/standalone/editor.gd", self.addon / "editor.gd")
        config.write_text(original.replace("plugin.gd", "editor.gd"))
        godot(self.project, "--editor", "--fixed-fps", "60", "--quit-after", "1800")
        config.write_text(original)
        (self.addon / "editor.gd").unlink()
        editor = (self.root / "Editor.app").rename(self.destination / "Editor.app")
        inspect(editor)
        assert b"signal_probe.rb" not in (editor / "Contents/Frameworks/libgame.dylib").read_bytes()
        launch(editor)

    def check_cli_export(self):
        instrument(self.project)
        self.changed = self.coin.read_text().replace(", coin_value)", ", coin_value * 3)")
        self.coin.write_text(self.changed)
        godot(self.project, *self.args)
        assert (self.root / "build/export-linked-mode").read_text() == "optimized"
        assert (self.addon / "libgame.dylib").read_bytes() == self.dev
        inspect(self.app)
        self.previous = fingerprint(self.app)

    def check_failed_export(self):
        self.coin.write_text(self.changed + "\ndef broken(\n")
        godot(self.project, *self.args, failure=True)
        assert fingerprint(self.app) == self.previous
        launch(self.app, True)

    def check_recovery(self):
        # Recovery must actually compile a new module.
        self.coin.write_text(self.changed.replace("coin_value * 3", "coin_value + 14"))
        godot(self.project, *self.args)
        game = Path("Contents/Frameworks/libgame.dylib")
        assert sha256((self.app / game).read_bytes()).digest() != self.previous[game]

    def check_relocated_app(self):
        moved = self.app.rename(self.destination / "Moved Platformer.app")
        self.project.rename(self.root / "offline")
        inspect(moved)
        launch(moved, True)

def godot(project, *args, failure=False):
    start = perf_counter()
    result = subprocess.run(["mise", "exec", "--", "godot", "--headless", "--path", project, *args],
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=180)
    log = result.stdout
    if failure:
        assert result.returncode and "Spinel export build failed" in log and "demo/coin.rb:" in log, log
        return
    assert not result.returncode and "ERROR:" not in log and "optimized gameplay ready" in log, log
    print(f"{args[0]} {perf_counter() - start:.2f}s", next(s for s in log.splitlines() if "optimized gameplay" in s))
    if "--editor" in args:
        assert "PASS: editor export" in log, log


def inspect(app):
    subprocess.run(["codesign", "--verify", "--deep", "--strict", app], check=True)
    contents = app / "Contents"
    libraries = list((contents / "Frameworks").glob("*.dylib"))
    assert {lib.name for lib in libraries} == {"libgame.dylib", "libspinel.dylib"}
    for binary in [*libraries, *list((contents / "MacOS").iterdir())]:
        assert subprocess.check_output(["lipo", "-archs", binary], text=True).strip() == "arm64"
        dependencies = subprocess.check_output(["otool", "-L", binary], text=True).splitlines()[1:]
        for line in dependencies:
            assert line.strip().startswith(("/usr/lib/", "/System/Library/", "@loader_path/")), line
        if binary.name == "libgame.dylib":
            assert any("@loader_path/libspinel.dylib" in line for line in dependencies)
            assert b"res://check.rb" not in binary.read_bytes()
        if binary.name == "libspinel.dylib":
            assert b"reload_gameplay" not in binary.read_bytes()
    pack = next(contents.glob("Resources/*.pck")).read_bytes()
    assert b"# AOT" in pack and b"class PlatformPlayer" not in pack and b"class Coin" not in pack
    assert b"plugin.gd" not in pack and b"check_platformer.gd" not in pack
    print(f"{app.name}: {sum(f.stat().st_size for f in contents.rglob('*') if f.is_file()) / 2**20:.2f} MiB")


def launch(app, gameplay=False):
    start = perf_counter()
    binary = next((app / "Contents/MacOS").iterdir())
    result = subprocess.run([binary, "--headless", "--fixed-fps", "60", "--quit-after", "600", "--verbose"],
                            cwd=app.parent, env={"HOME": str(app.parent), "PATH": "/nonexistent"},
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=30)
    log = result.stdout
    assert not result.returncode and "ERROR:" not in log and "Ruby error" not in log, log
    assert "res://coin.rb" in log and "res://hazard.rb" in log and "Spinel:" not in log, log
    if gameplay:
        assert "PASS: jump" in log, log
    print(f"PASS: {app.name} standalone run {perf_counter() - start:.2f}s")


def instrument(project):
    # Release templates ignore --script. Run the existing input driver as a
    # test-only autoload against the actual boot scene in this copy.
    shutil.copy2(FIXTURES / "signal_probe.rb", project)
    driver = (FIXTURES / "check_platformer.gd").read_text()
    driver = driver.replace("extends SceneTree", "extends Node").replace("_initialize()", "_ready()")
    driver = driver.replace("quit(", "get_tree().quit(").replace("await physics_frame", "await get_tree().physics_frame")
    driver = driver.replace('load("res://platformer.tscn").instantiate()\n    root.add_child(scene)',
                            "get_tree().current_scene")
    driver = driver.replace('score.text == "1"', 'score.text == "21"')
    (project / "observer.gd").write_text(driver)
    with (project / "project.godot").open("a") as config:
        config.write('\n[autoload]\nObserver="*res://observer.gd"\n')
    coin = project / "coin.tscn"
    coin.write_text(coin.read_text().replace('script = ExtResource("1")', 'script = ExtResource("1")\ncoin_value = 7'))


def fingerprint(app):
    return {p.relative_to(app): sha256(p.read_bytes()).digest() for p in app.rglob("*") if p.is_file()}

if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as source, tempfile.TemporaryDirectory() as destination:
        MacExportCheck(Path(source), Path(destination)).main()
