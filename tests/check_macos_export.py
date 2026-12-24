"""Exercise the Godot 4.8 editor export dialog and release CLI on Apple Silicon."""
from hashlib import sha256
from pathlib import Path
import shutil
import subprocess
import tempfile
from time import perf_counter

from check_iteration import build, copy_project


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
    driver = (project / "check_platformer.gd").read_text()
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


def check(root, destination):
    project = copy_project(root)
    addon = project / "addons/godot_spinel"
    if (addon / ".export").exists():
        shutil.rmtree(addon / ".export")
    build(root, "Start from an editor build")
    dev = (addon / "libgame.dylib").read_bytes()
    config = addon / "plugin.cfg"
    original = config.read_text()
    shutil.copyfile("tests/standalone/editor.gd", addon / "editor.gd")
    config.write_text(original.replace("plugin.gd", "editor.gd"))
    godot(project, "--editor", "--fixed-fps", "60", "--quit-after", "1800")
    config.write_text(original)
    (addon / "editor.gd").unlink()
    editor = (root / "Editor.app").rename(destination / "Editor.app")
    inspect(editor)
    launch(editor)

    instrument(project)
    coin = project / "coin.rb"
    changed = coin.read_text().replace(", coin_value)", ", coin_value * 3)")
    coin.write_text(changed)
    app = root / "Release.app"
    args = ("--export-release", "macOS", app)
    godot(project, *args)
    assert (root / "build/export-linked-mode").read_text() == "optimized"
    assert (addon / "libgame.dylib").read_bytes() == dev
    inspect(app)
    previous = fingerprint(app)
    coin.write_text(changed + "\ndef broken(\n")
    godot(project, *args, failure=True)
    assert fingerprint(app) == previous
    launch(app, True)
    # Recovery must actually compile a new module, not reuse the previous one.
    coin.write_text(changed.replace("coin_value * 3", "coin_value + 14"))
    godot(project, *args)
    game = Path("Contents/Frameworks/libgame.dylib")
    assert sha256((app / game).read_bytes()).digest() != previous[game]
    moved = app.rename(destination / "Moved Platformer.app")
    project.rename(root / "offline")
    inspect(moved)
    launch(moved, True)


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as source, tempfile.TemporaryDirectory() as destination:
        check(Path(source), Path(destination))
