"""Measure edit builds and exercise the real plugin in a disposable platformer."""
from pathlib import Path
import shutil
import subprocess
import tempfile
from time import perf_counter

from check_exports import run


def build(root, label):
    print(label, flush=True)
    start = perf_counter()
    subprocess.run(["./build.sh", "--editor", "--timing"], cwd=root, check=True)
    print(f"Wall time {(perf_counter() - start) * 1000:.1f} ms", flush=True)


def copy_project(root):
    project = root / "demo"
    for name in ("build.sh", "mise.toml"):
        shutil.copy2(name, root)
    for name in ("demo", "src"):
        shutil.copytree(name, root / name, ignore=shutil.ignore_patterns(".godot", "__pycache__"))
    cache = root / "build"
    cache.mkdir()
    for name in ("extension_api.json", "cpp", "runtime"):
        (cache / name).symlink_to((Path("build") / name).resolve(strict=True))
    return project


def check(root):
    project = copy_project(root)
    cache = root / "build"
    addon = project / "addons/godot_spinel"
    shutil.copyfile("tests/exports/live.gd", addon / "live.gd")
    config = addon / "plugin.cfg"
    config.write_text(config.read_text().replace("plugin.gd", "live.gd"))
    build(root, "Initial")
    library = next(addon.glob("libgame.*"))
    host = library.with_name("libspinel" + library.suffix)

    def stamps():
        return {p.name: p.stat().st_mtime_ns for p in [host, library, *cache.glob("*.o")]}
    initial = stamps()
    build(root, "Unchanged")
    assert stamps() == initial
    for label, filename, old, new in [
        ("Gameplay", "platform_player.rb", "* speed", "* speed * 0.5"),
        ("Helper", "lib/movement.rb", "120.0", "130.0"),
        ("Export", "platform_player.rb", "360.0", "380.0"),
    ]:
        path = project / filename
        original = path.read_text()
        assert old in original
        path.write_text(original.replace(old, new))
        before = stamps()
        build(root, label)
        after = stamps()
        for name in (host.name, "ruby.o", "runtime.o"):
            assert initial[name] == after[name], name
        assert after[library.name] != before[library.name]
        assert (after["scripts.o"] != before["scripts.o"]) == (label == "Export")
        path.write_text(original)
        subprocess.run(["./build.sh", "--editor"], cwd=root, check=True)
    run(project, "--editor")
    run(project, "--script", "check_platformer.gd")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as temp:
        check(Path(temp))
