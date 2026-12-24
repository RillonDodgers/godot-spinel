"""Build two platformers and swap modules inside one headless Godot process."""
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

from check_exports import run
from check_iteration import build, copy_project


def check(root):
    project = copy_project(root)
    addon = project / "addons/godot_spinel"
    library = addon / ("libgame.dylib" if sys.platform == "darwin" else "libgame.so")
    host = library.with_name("libspinel" + library.suffix)
    build(root, "Original platformer")
    stamp = host.stat().st_mtime_ns
    shutil.copyfile(library, addon / ".original")
    player = project / "platform_player.rb"
    original = player.read_text()
    player.write_text(original.replace("* speed", "* speed * 2.0").replace("360.0", "400.0"))
    build(root, "Changed movement and default speed")
    assert host.stat().st_mtime_ns == stamp
    library.rename(addon / ".changed")
    player.write_text(original)
    shutil.copyfile(addon / ".original", library)
    # A valid dynamic library with an incompatible API must never be activated.
    subprocess.run(["cc", "-dynamiclib" if sys.platform == "darwin" else "-shared",
                    "-fPIC", "-std=c++17", "-Isrc", "-x", "c++", "-", "-o", addon / ".invalid"],
                   input='''#include "scripts.h"
                   extern "C" const GameAPI *spinel_game() {
                       static const GameAPI bad = {GAME_ABI + 1};
                       return &bad;
                   }''',
                   text=True, check=True)
    run(project, "--script", str(Path("tests/reload/swap.gd").resolve()))
    assert not list(addon.glob(".spinel-*"))


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as temp:
        check(Path(temp))
