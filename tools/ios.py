"""Export the Pulse example as a physical iOS Xcode project."""
import os
from pathlib import Path
import re
import shutil
import tempfile

from build import NativeBuild, ScriptGenerator, binding_metadata, build_cpp, run

ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "build/ios"
SDK = ("xcrun", "--sdk", "iphoneos")
TARGET = ("-target", "arm64-apple-ios16.0")


def stage(team, bundle):
    for name in ("build.py", "mise.toml", ".clang-format", ".rufo"):
        shutil.copy2(ROOT / name, name)
    shutil.copytree(ROOT / "src", "src")
    shutil.copytree(ROOT / "examples/pulse", "demo", ignore=shutil.ignore_patterns(".godot"))
    # Register Ruby before Godot scans scripts and imports the icon on a clean project.
    Path("demo/.godot").mkdir()
    Path("demo/.godot/extension_list.cfg").write_text("res://pulse.gdextension\n")
    preset = Path("demo/export_presets.cfg")
    preset.write_text(preset.read_text().replace("@TEAM@", team).replace("@BUNDLE@", bundle))
    shutil.copy2(ROOT / "demo/addons/godot_spinel/libspinel.dylib", "demo")
    Path("build").mkdir()
    shutil.copy2(ROOT / "build/extension_api.json", "build")
    # Never link a cached Mac object into a device archive.
    ignore = shutil.ignore_patterns("*.o", "*.a", "gen", ".active-profile", ".sconsign*")
    for name in ("cpp", "runtime"):
        shutil.copytree(ROOT / "build" / name, Path("build") / name, ignore=ignore)


def compile_archive():
    ScriptGenerator(binding_metadata()).main()
    cpp = build_cpp("ios", "arm64", True, "platform=ios", "ios_min_version=16.0")
    native = NativeBuild(cpp, Path("demo/libpulse.a"), "release")
    native.cc = (*SDK, "clang", *TARGET)
    native.cxx = (*SDK, "clang++", *TARGET, "-DSPINEL_STATIC_GAME")
    run("gmake", "-j6", "CC=" + " ".join(native.cc), "lib/libspinel_rt_pic.a", cwd="build/runtime")
    native.compile()
    run("xcrun", "libtool", "-static", "-o", native.target, native.bridge, cpp, *native.game_objects)


def main():
    team = os.getenv("IOS_TEAM", "")
    bundle = os.getenv("IOS_BUNDLE", "")
    if not re.fullmatch("[A-Z0-9]{10}", team) or not re.fullmatch(r"[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+", bundle):
        raise SystemExit("Set IOS_TEAM and IOS_BUNDLE as described in docs/ios.md")
    os.environ["SPINEL_PROFILE"] = "pulse"
    OUTPUT.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=ROOT / "build") as work:
        os.chdir(work)
        try:
            stage(team, bundle)
            compile_archive()
            run("godot", "--headless", "--path", "demo", "--import")
            run("godot", "--headless", "--path", "demo", "--export-release", "iOS", OUTPUT / "Pulse.xcodeproj")
        finally:
            os.chdir(ROOT)


if __name__ == "__main__":
    main()
