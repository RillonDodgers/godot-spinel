"""Build two platformers and swap modules inside one headless Godot process."""
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

from .support import run
from tools.project import build, copy_project

class ReloadCheck:
    def __init__(self, root):
        self.root = root
        self.project = copy_project(root, fixtures=True)
        self.addon = self.project / "addons/godot_spinel"
        self.library = self.addon / ("libgame.dylib" if sys.platform == "darwin" else "libgame.so")

    def main(self):
        self.build_variants()
        self.build_incompatible_library()
        subprocess.run(["mise", "exec", "--", "godot", "--headless", "--path", self.project, "--import"], check=True)
        run(self.project, "--script", str(Path("tests/reload/swap.gd").resolve()))
        assert not list(self.addon.glob(".spinel-*"))

    def build_variants(self):
        host = self.library.with_name("libspinel" + self.library.suffix)
        build(self.root, "Original platformer")
        stamp = host.stat().st_mtime_ns
        shutil.copyfile(self.library, self.addon / ".original")
        player = self.project / "platform_player.rb"
        original = player.read_text()
        player.write_text(original.replace("* speed", "* speed * 2.0").replace("360.0", "400.0"))
        build(self.root, "Changed movement and default speed")
        assert host.stat().st_mtime_ns == stamp
        self.library.rename(self.addon / ".changed")
        player.write_text(original)
        shutil.copyfile(self.addon / ".original", self.library)

    def build_incompatible_library(self):
        # A valid dynamic library with an incompatible API must never be activated.
        subprocess.run(["cc", "-dynamiclib" if sys.platform == "darwin" else "-shared",
                        "-fPIC", "-std=c++17", "-Isrc", "-x", "c++", "-", "-o", self.addon / ".invalid"],
                       input='''#include "scripts.h"
                       extern "C" const GameAPI *spinel_game() {
                           static const GameAPI bad = {GAME_ABI + 1};
                           return &bad;
                       }''',
                       text=True, check=True)

if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as temp:
        ReloadCheck(Path(temp)).main()
