"""Build real Ruby scripts without adding optional classes to the small demo."""
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

from tools.project import copy_project, build
from .support import compare_clean, run


def check(root):
    project = copy_project(root, fixtures=True)
    cache = root / "build"
    # Only this disposable build needs the intermediate Milestone 10 selection.
    with (root / "src/selection.py").open("a") as selection:
        selection.write('\nPROFILES["probe"] = ("meters", "geometry")\n')
    for source in Path("tests/families").iterdir():
        if source.name == "expanded.rb" and os.environ["SPINEL_PROFILE"] != "expanded":
            continue
        shutil.copyfile(source, project / source.name)
    build(root, os.environ["SPINEL_PROFILE"])
    subprocess.run([sys.executable, Path("tests/check_rbs.py").resolve()], cwd=root, check=True)
    run(project, "--script", "check.gd")
    outputs = {cache / "profile.json": "ProgressBar", cache / "bindings.rb": "get_progress_bar",
               cache / "bindings.rbs": "get_progress_bar", cache / "bindings.inc": "gs_progressbar_",
               cache / "export_rules.inc": "get_progress_bar"}
    assert all(key in path.read_text() for path, key in outputs.items())
    for file in ("probe.rb", "expanded.rb", "probe.tscn", "check.gd"):
        (project / file).unlink(missing_ok=True)
    os.environ["SPINEL_PROFILE"] = "demo"
    build(root, "Remove optional families")
    assert all(key not in path.read_text() for path, key in outputs.items())
    compare_clean(root, "check_bindings.rb")
    files = [*outputs, cache / "binding-names.json", cache / "flags", *cache.glob("*.o"),
             *cache.glob("cpp/bin/*.a"), *project.glob("addons/godot_spinel/lib*.*")]
    stamps = {path: path.stat().st_mtime_ns for path in files}
    build(root, "Unchanged demo")
    assert all(path.stat().st_mtime_ns == stamp for path, stamp in stamps.items())
    print("PASS: optional family removal and unchanged build")


if __name__ == "__main__":
    os.environ.setdefault("SPINEL_PROFILE", "probe")
    with tempfile.TemporaryDirectory() as temp:
        check(Path(temp))
