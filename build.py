"""Shared build driver for mise, Godot and disposable projects."""
import argparse
import fcntl
import json
import logging
import os
from pathlib import Path
import platform
import shutil
import subprocess
import sys
import tempfile
from time import perf_counter

from src.build_native import BUILD, NativeBuild, elapsed
from src.generate import BINDING_OUTPUTS, ScriptGenerator, binding_metadata, update
from src.selection import profile

CPP = BUILD / "cpp"
REVISION = "7d69bf214ce5f4bd2a75ce9047f606bdd536e679"
ADDON = Path("demo/addons/godot_spinel")
API = BUILD / "extension_api.json"


def run(*args, **kwargs):
    subprocess.run(args, check=True, **kwargs)


def fetch_cpp():
    if not CPP.exists():
        with tempfile.TemporaryDirectory(dir=BUILD) as temp:
            source = Path(temp) / "cpp"
            source.mkdir()
            if shutil.which("gh"):
                archive = Path(temp) / "cpp.tar.gz"
                with archive.open("wb") as stream:
                    run("gh", "api", f"repos/godotengine/godot-cpp/tarball/{REVISION}", stdout=stream)
                run("tar", "-xzf", archive, "--strip-components=1", "-C", source)
                (source / ".revision").write_text(REVISION)
            else:
                run("git", "init", "-q", source)
                run("git", "fetch", "--depth=1", "https://github.com/godotengine/godot-cpp.git", REVISION, cwd=source)
                run("git", "checkout", "-q", "--detach", "FETCH_HEAD", cwd=source)
            source.rename(CPP)
    if (CPP / ".git").exists():
        actual = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=CPP, text=True)
    else:
        actual = (CPP / ".revision").read_text()
    if actual.strip() != REVISION:
        sys.exit(f"Expected godot-cpp {REVISION} in {CPP}")


def build_cpp(host, arch, release, *options):
    fetch_cpp()
    target = "template_release" if release else "template_debug"
    archive = CPP / "bin" / f"libgodot-cpp.{host}.{target}.{arch}.a"
    # Debug and release have separate archives but share generated headers.
    active = CPP / ".active-profile"
    stamps = [archive.with_suffix(".a.profile"), active]
    selection = (BUILD / "profile.json").resolve()
    if not archive.exists() or any(not p.exists() or p.read_bytes() != selection.read_bytes() for p in stamps):
        active.unlink(missing_ok=True)
        run("mise", "x", "uv@0.14.0", "--", "uvx", "--from", "scons==4.11.1", "scons", "-j8",
            *options, f"arch={arch}", "api_version=4.8", f"build_profile={selection}", f"target={target}", cwd=CPP)
        for stamp in stamps:
            shutil.copyfile(selection, stamp)
    return archive


def build_runtime(host):
    if NativeBuild.RUNTIME_ARCHIVE.exists():
        return
    source = Path.home() / "Downloads/spinel-2026.12.22.1"
    source = Path(os.environ.get("SPINEL_SRC") or (source if source.is_dir() else "../spinel"))
    if not (source / "Makefile").is_file():
        sys.exit("Set SPINEL_SRC to the Spinel 2026.12.22.1 source directory.")
    runtime = BUILD / "runtime"
    runtime.mkdir(exist_ok=True)
    run("cp", "-a", source / "Makefile", *source.glob("*.mk"),
        *(source / name for name in ("mk", "lib", "tools", "src")), runtime)
    run("gmake" if host == "macos" else "make", "-j4", "lib/libspinel_rt_pic.a", cwd=runtime)


def clean():
    # build/ also contains user-managed SDKs, exported apps and measurements.
    for path in BINDING_OUTPUTS:
        path.unlink(missing_ok=True)
    for name in """extension_api.json coverage.txt scripts.inc export_rules.inc
                   entry.rb compiled.rb scripts.sha256 ruby-sources.sha256 flags cflags game.h game.c game.pch spinel/game.c spinel/game.h
                   ruby.o ruby-release.o scripts.o runtime.o module_gc.o game-editor.o game-optimized.o
                   linked-mode export-linked-mode""".split():
        (BUILD / name).unlink(missing_ok=True)
    for path in (BUILD, ADDON, ADDON / ".export"):
        for name in ("libspinel", "libgame"):
            for ext in (".so", ".dylib"):
                (path / (name + ext)).unlink(missing_ok=True)


def build(mode):
    if mode == "clean":
        return clean()
    profile()  # Validate before fetching dependencies.
    if not API.exists() or not API.stat().st_size or Path("mise.toml").stat().st_mtime_ns > API.stat().st_mtime_ns:
        run("mise", "exec", "--", "godot", "--headless", "--dump-extension-api", cwd=BUILD)
    if mode == "coverage":
        from src.api_coverage import coverage
        summary, report = coverage(json.loads(API.read_text()))
        update(BUILD / "coverage.txt", report)
        print(summary, "Full report in build/coverage.txt", sep="\n")
        return

    arch = platform.machine()
    release = mode == "release"
    if (sys.platform, arch) == ("darwin", "arm64"):
        host, library = "macos", "libgame.dylib"
    elif (sys.platform, arch) == ("linux", "x86_64") and not release:
        host, library = "linux", "libgame.so"
    else:
        sys.exit(f"Unsupported host for {mode}: {sys.platform} {arch}")
    started = perf_counter()
    generator = ScriptGenerator(binding_metadata())
    elapsed("Bindings", started)
    started = perf_counter()
    archive = build_cpp(host, arch, release)
    elapsed("godot-cpp", started)
    build_runtime(host)
    extensions = Path("demo/.godot/extension_list.cfg")
    if not extensions.exists():
        extensions.parent.mkdir(exist_ok=True)
        extensions.write_text("res://addons/godot_spinel/spinel.gdextension\n")
    directory = ADDON / ".export" if release else ADDON
    directory.mkdir(exist_ok=True)
    NativeBuild(archive, directory / library, mode).main(generator)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", nargs="?", default="optimized",
                        choices=("optimized", "editor", "watch", "release", "coverage", "clean"))
    parser.add_argument("--timing", action="store_true")
    args = parser.parse_args()
    if args.timing:
        logging.basicConfig(level=logging.INFO, format="%(message)s", stream=sys.stdout)
    os.chdir(Path(__file__).resolve().parent)
    BUILD.mkdir(exist_ok=True)
    with (BUILD / "build.lock").open("w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        build(args.mode)


if __name__ == "__main__":
    try:
        main()
    except subprocess.CalledProcessError as error:
        sys.exit(error.returncode)
    except ValueError as error:
        sys.exit(str(error))
