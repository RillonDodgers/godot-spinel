"""Measure edit builds and exercise the real plugin in a disposable platformer."""
from pathlib import Path
import shutil
import tempfile

from tools.project import build, copy_project
from .support import run


class IterationCheck:
    def __init__(self, root):
        self.root = root
        self.project = copy_project(root, fixtures=True)
        self.cache = root / "build"
        self.addon = self.project / "addons/godot_spinel"

    def main(self):
        self.install_plugin()
        self.check_unchanged_build()
        self.check_edit("Gameplay", "platform_player.rb", "* speed", "* speed * 0.5")
        self.check_edit("Helper", "lib/movement.rb", "120.0", "130.0")
        self.check_edit("Export", "platform_player.rb", "360.0", "380.0", metadata_changed=True)
        run(self.project, "--editor")
        run(self.project, "--script", "check_platformer.gd")

    def install_plugin(self):
        shutil.copyfile("tests/exports/live.gd", self.addon / "live.gd")
        config = self.addon / "plugin.cfg"
        config.write_text(config.read_text().replace("plugin.gd", "live.gd"))

    def check_unchanged_build(self):
        build(self.root, "Initial")
        self.library = next(self.addon.glob("libgame.*"))
        self.host = self.library.with_name("libspinel" + self.library.suffix)
        self.initial = self.stamps()
        names = self.cache / "binding-names.json"
        stamp = names.stat().st_mtime_ns
        (self.root / ".clang-format").touch()
        build(self.root, "Reformat with identical settings")
        assert names.stat().st_mtime_ns > stamp
        assert self.stamps() == self.initial
        self.binding_stamp = names.stat().st_mtime_ns
        build(self.root, "Unchanged")
        assert self.stamps() == self.initial

    def stamps(self):
        files = [self.host, self.library, self.cache / "bindings.rb", self.cache / "bindings.inc",
                 *self.cache.glob("*.o")]
        return {path.name: path.stat().st_mtime_ns for path in files}

    def check_edit(self, label, filename, old, new, metadata_changed=False):
        path = self.project / filename
        original = path.read_text()
        assert old in original
        path.write_text(original.replace(old, new))
        before = self.stamps()
        build(self.root, label)
        after = self.stamps()
        for name in (self.host.name, "ruby.o", "runtime.o"):
            assert self.initial[name] == after[name], name
        assert (self.cache / "binding-names.json").stat().st_mtime_ns == self.binding_stamp
        assert after[self.library.name] != before[self.library.name]
        assert (after["scripts.o"] != before["scripts.o"]) == metadata_changed
        path.write_text(original)
        build(self.root, "Restore original")

if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as temp:
        IterationCheck(Path(temp)).main()
