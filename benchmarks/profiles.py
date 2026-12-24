"""Compare Apple Silicon editor builds with local dependencies, from the repo root."""
from pathlib import Path
import os
import re
import shutil
import subprocess
import sys
import tempfile
from time import perf_counter

sys.path.insert(0, str(Path("tests").resolve()))
from check_iteration import copy_project


def compare(root, profile):
    env = dict(os.environ, SPINEL_PROFILE=profile)
    project = copy_project(root)
    cache = root / "build"
    cpp = cache / "cpp"
    cpp.unlink()  # replace the disposable project's shared symlink with clean sources
    shutil.copytree("build/cpp", cpp, ignore=shutil.ignore_patterns(
        "*.o", "*.a", "gen", ".active-profile", "*.a.profile", ".sconsign*", "__pycache__"))
    addon = project / "addons/godot_spinel"
    for path in addon.glob("lib*.dylib"):
        path.unlink()
    print(profile, flush=True)
    subprocess.run(["./build.sh", "--coverage"], cwd=root, env=env, check=True)

    def build(label):
        start = perf_counter()
        result = subprocess.run(["./build.sh", "--editor", "--timing"], cwd=root, env=env,
                                stdout=subprocess.PIPE, text=True, check=True)
        print(label, round(perf_counter() - start, 3), "s", flush=True)
        print("\n".join(line for line in result.stdout.splitlines() if line.endswith(" ms")))

    build("clean")
    files = [*cache.glob("*.o"), *cache.glob("bindings.*"), cache / "binding-names.json",
             cache / "profile.json", cache / "flags", *addon.glob("lib*.dylib")]
    stamps = {p: p.stat().st_mtime_ns for p in files}
    build("unchanged")
    assert all(p.stat().st_mtime_ns == stamp for p, stamp in stamps.items())
    for path in sorted(addon.glob("lib*.dylib")):
        print(path.name, path.stat().st_size, "bytes")
    godot = subprocess.check_output(["mise", "which", "godot"], text=True).strip()
    result = subprocess.run(["/usr/bin/time", "-l", godot, "--headless", "--path", project,
                             "--fixed-fps", "60", "--script", "check_platformer.gd"],
                            capture_output=True, text=True, check=True)
    assert "PASS:" in result.stdout and "ERROR:" not in result.stderr, result
    print("Peak Godot RSS", re.search(r"(\d+)\s+maximum resident set size", result.stderr)[1], "bytes")
    player = project / "platform_player.rb"
    source = player.read_text()
    assert "360.0" in source
    player.write_text(source.replace("360.0", "380.0"))
    build("gameplay edit")
    assert (cache / "ruby.o").stat().st_mtime_ns == stamps[cache / "ruby.o"]


if __name__ == "__main__":
    for name in ("demo", "expanded"):
        with tempfile.TemporaryDirectory() as tmp:
            compare(Path(tmp), name)
