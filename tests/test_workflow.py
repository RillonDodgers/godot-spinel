"""Guard the public build interface and the boundary between demo and tests."""
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

from src.generate import ruby_files
from tools.project import DRIVER, FIXTURES


class WorkflowTest(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        shutil.copy2("build.py", self.root)
        shutil.copytree("src", self.root / "src")

    def test_clean_only_removes_generated_outputs(self):
        generated = ("build/wrappers.json", "build/compiled.rb", "build/scripts.sha256",
                     "build/bindings.rb", "build/game-editor.o", "build/spinel/game.c",
                     "demo/addons/godot_spinel/libgame.so", "demo/addons/godot_spinel/.export/libspinel.dylib")
        keep = ("build/cpp/.revision", "build/runtime/lib/libspinel_rt_pic.a", "build/bench/results.json",
                "build/net/macos.zip", "build/Platformer.app/Contents/info", "demo/addons/godot_spinel/plugin.gd")
        for name in generated + keep:
            file = self.root / name
            file.parent.mkdir(parents=True, exist_ok=True)
            file.write_text("original")
        for _ in range(2):
            subprocess.run([*DRIVER, "clean"], cwd=self.root, check=True)
        for name in generated:
            self.assertFalse((self.root / name).exists(), name)
        for name in keep:
            self.assertEqual((self.root / name).read_text(), "original", name)

    def test_invalid_mode_fails_before_setup(self):
        result = subprocess.run([*DRIVER, "unknown"], cwd=self.root, capture_output=True, text=True)
        self.assertEqual(result.returncode, 2)
        self.assertIn("invalid choice", result.stderr)
        self.assertFalse((self.root / "build").exists())

    def test_fixtures_do_not_overlap_demo(self):
        fixtures = {file.name for file in FIXTURES.iterdir()}
        self.assertFalse(fixtures.intersection(file.name for file in ruby_files()))
        self.assertFalse(fixtures.intersection(file.name for file in Path("demo").iterdir()))
