"""Check actual editor controls and serialized gameplay in a disposable demo copy."""
from pathlib import Path
import shutil
import tempfile

from .support import run


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as temp:
        project = Path(temp) / "demo"
        shutil.copytree("demo", project, ignore=shutil.ignore_patterns(".godot"))
        (project / ".godot").mkdir()
        (project / ".godot/extension_list.cfg").write_text("res://addons/godot_spinel/spinel.gdextension\n")
        shutil.copyfile("tests/exports/editor.gd", project / "addons/godot_spinel/plugin.gd")
        run(project, "--editor", "--", "--save")
        run(project, "--editor", "--", "--reopen")
        run(project, "--script", str(Path("tests/exports/runtime.gd").resolve()))
