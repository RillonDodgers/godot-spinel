"""Disposable workspaces for integration checks and performance measurements."""
from pathlib import Path
import shutil
import subprocess
import sys
from time import perf_counter

DRIVER = [sys.executable, "-B", "build.py"]
FIXTURES = Path("tests/fixtures")


def copy_project(root, *, fixtures=False, clean_cpp=False):
    project = root / "demo"
    for name in ("build.py", "mise.toml", ".rufo", ".clang-format"):
        shutil.copy2(name, root)
    for name in ("demo", "src"):
        shutil.copytree(name, root / name, ignore=shutil.ignore_patterns(
            ".godot", "__pycache__", ".export", "libgame.*", "libspinel.*"))
    if fixtures:
        shutil.copytree(FIXTURES, project, dirs_exist_ok=True)
    cache = root / "build"
    cache.mkdir()
    for name in ("extension_api.json", "runtime"):
        (cache / name).symlink_to((Path("build") / name).resolve(strict=True))
    # SCons rewrites shared generated headers when the selection changes.
    ignore = shutil.ignore_patterns("*.o", "*.a", "gen", ".active-profile", "*.a.profile",
                                    ".sconsign*", "__pycache__") if clean_cpp else None
    shutil.copytree("build/cpp", cache / "cpp", ignore=ignore)
    return project


def build(root, label):
    print(label, flush=True)
    start = perf_counter()
    subprocess.run([*DRIVER, "editor", "--timing"], cwd=root, check=True)
    print(f"Wall time {(perf_counter() - start) * 1000:.1f} ms", flush=True)
