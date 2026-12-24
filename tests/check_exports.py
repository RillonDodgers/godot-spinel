"""Check actual editor controls and serialized gameplay in a disposable demo copy."""
from pathlib import Path
import shutil
import subprocess
import tempfile


def run(project, *args):
    result = subprocess.run(["mise", "exec", "--", "godot", "--headless", "--path", str(project),
                             "--fixed-fps", "60", "--quit-after", "1800", *args],
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=60)
    if result.returncode or "ERROR:" in result.stdout or "PASS:" not in result.stdout:
        raise SystemExit(result.stdout)
    print(next(line for line in result.stdout.splitlines() if "PASS:" in line))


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
