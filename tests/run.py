"""Run from the repository root with mise run test."""
import argparse
import os
from pathlib import Path
import subprocess
import sys
import tempfile

from tools.project import DRIVER, copy_project
from .support import run


def scenes(display):
    with tempfile.TemporaryDirectory() as temp:
        root = Path(temp)
        project = copy_project(root, fixtures=True)
        subprocess.run(DRIVER, cwd=root, check=True)
        subprocess.run(["mise", "exec", "--", "godot", "--headless", "--path", project, "--import"], check=True)
        for script in ("check_inventory.gd", "check_exports.rb", "check_bindings.rb", "check_animation.gd",
                       "check_resources.gd", "check.rb", "check_stream.rb"):
            run(project, "--script", script)
        for fps in (30, 60, 120):
            for script in ("check_platformer.gd", "check_motion.rb"):
                run(project, "--script", script, fps=fps)
        if display:
            run(project, "--script", "check_mouse.rb", display=True)
        else:
            print("SKIP mouse mode (requires --display and a native display)")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--display", action="store_true", help="also test native mouse mode")
    args = parser.parse_args()
    python = [sys.executable, "-B", "-m"]
    subprocess.run([*python, "unittest", "discover", "-s", "tests"], check=True)
    subprocess.run(DRIVER, check=True)
    for name in ("rbs", "exports", "iteration", "reload", "auto_reload"):
        subprocess.run([*python, "tests.check_" + name], check=True)
    scenes(args.display)
    for profile in ("probe", "expanded"):
        subprocess.run([*python, "tests.check_families"], check=True, env=dict(os.environ, SPINEL_PROFILE=profile))
    template = Path.home() / "Library/Application Support/Godot/export_templates/4.8.stable/macos.zip"
    if sys.platform == "darwin" and template.exists():
        subprocess.run([*python, "tests.check_macos_export"], check=True)
    else:
        print("SKIP standalone export (requires Apple Silicon and Godot 4.8 macOS template)")


if __name__ == "__main__":
    try:
        main()
    except subprocess.CalledProcessError as error:
        sys.exit(error.returncode)
