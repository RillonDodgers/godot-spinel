"""Build independent native units, publishing only a completely linked extension."""
from hashlib import sha256
from pathlib import Path
import os
import subprocess
import sys
from time import perf_counter

from generate import ScriptGenerator, ruby_files, update

BUILD = Path("build")
RUNTIME = BUILD / "runtime/lib"
BRIDGE = ["-std=c++17", "-O2", "-fPIC", "-fvisibility=hidden",
          "-Ibuild/cpp/gen/include", "-Ibuild/cpp/include",
          "-Ibuild/cpp/gdextension", "-Ibuild"]
TOOLS = ["build.sh", __file__]

class NativeBuild:
    RUNTIME_ARCHIVE = RUNTIME / "libspinel_rt_pic.a"

    def __init__(self, archive, target, options):
        self.archive = archive
        self.target = target
        self.host = target.with_name("libspinel" + target.suffix)
        self.editor = "--editor" in options
        self.exporting = "--export" in options
        self.watch = "--watch" in options
        self.mac = sys.platform == "darwin"
        self.mode = "editor" if self.editor else "optimized"
        self.last_mode = BUILD / ("export-linked-mode" if self.exporting else "linked-mode")
        self.game = BUILD / f"game-{self.mode}.o"
        self.bridge = BUILD / ("ruby-release.o" if self.exporting else "ruby.o")
        self.scripts = BUILD / "scripts.o"
        self.runtime = BUILD / "runtime.o"
        self.collector = BUILD / "module_gc.o"

    def main(self):
        self.initial = revision()
        started = perf_counter()
        try:
            ScriptGenerator(self.exporting).main()
            elapsed("Generation", started)
            self.compile()
            self.link()
            if self.watch:
                print("SPINEL_GAME " + sha256(self.target.read_bytes()).hexdigest())
            elapsed("Native build total", started)
        finally:
            # Cover failed compilations and cached builds as well.
            self.check_revision()

    def check_revision(self):
        if self.initial is None or revision() != self.initial:
            # A later retry must run Spinel again, even if the edit was reverted.
            (BUILD / "flags").unlink(missing_ok=True)
            sys.exit(75 if self.watch else "Ruby sources changed during build. Retry.")

    def compile(self):
        pending = [unit for unit in self.native_units() if unit.needs_build]
        if not pending:
            self.compile_gameplay()
            return

        from concurrent.futures import ThreadPoolExecutor
        with ThreadPoolExecutor(max_workers=len(pending)) as pool:
            jobs = [pool.submit(unit.compile) for unit in pending]
            self.compile_gameplay()
            for job in jobs:
                job.result()

    def native_units(self):
        defines = ["-DSPINEL_STANDALONE"] if self.exporting else ["-DDEBUG_ENABLED", "-DDEBUG_METHODS_ENABLED"]
        return [
            CompileUnit(
                self.collector, "src/module_gc.c",
                ["cc", "-O2", "-ffp-contract=off", "-fPIC", "-Ibuild/runtime/lib",
                 "-Ibuild/runtime/lib/regexp", "-Ibuild/runtime/lib/regexp/shim"],
                RUNTIME / "sp_gc.c", self.RUNTIME_ARCHIVE
            ),
            CompileUnit(
                self.bridge, "src/ruby.cpp", ["c++", *BRIDGE, *defines],
                "src/scripts.h", "build/bindings.inc", "build/export_rules.inc", self.archive
            ),
            CompileUnit(
                self.scripts, "src/module.cpp",
                ["c++", "-std=c++17", "-Ibuild", "-fPIC", "-fvisibility=hidden"],
                "build/scripts.inc", "src/scripts.h"
            ),
        ]

    def compile_gameplay(self):
        flags = ["cc", "-fPIC", *spinel(), "-Ibuild", "-Ibuild/runtime/lib",
                 "-Ibuild/runtime/lib/regexp", "-Wno-comment", "-Wno-unused-value"]
        deps = ["build/cflags", self.RUNTIME_ARCHIVE]
        CompileUnit(self.runtime, "src/runtime.c", [*flags, "-O2"], "build/game.h", *deps).compile()
        flags.append("-O0" if self.editor else "-O2")
        if self.mac:
            flags.append("-Wno-parentheses-equality")
        if self.editor and self.mac:
            # Apple Clang can reuse the large Spinel kernel header on every edit.
            pch = BUILD / "game.pch"
            flags.append("-DSPINEL_EXT_KERNEL=1")
            CompileUnit(pch, RUNTIME / "spinel_rt.h", [*flags, "-x", "c-header"], *deps).compile()
            flags.extend(["-include-pch", str(pch)])
            deps.append(pch)
        CompileUnit(self.game, "build/game.c", flags, *deps).compile()

    @property
    def game_objects(self):
        return [self.scripts, self.runtime, self.collector, self.game, self.RUNTIME_ARCHIVE]

    @property
    def linker(self):
        return ["c++", "-dynamiclib"] if self.mac else ["c++", "-shared", "-Wl,-z,defs"]

    def link(self):
        rebuild_host = stale(self.host, self.bridge, self.archive)
        if self.watch:
            self.check_revision()
            if rebuild_host:
                sys.exit("Spinel bridge changed. Rebuild and restart Godot.")
        if not rebuild_host and not self.needs_game_link():
            return

        started = perf_counter()
        # Stage both links before touching either installed library.
        dependency = self.link_host() if rebuild_host else self.host
        library = self.link_game(dependency)
        if self.watch and self.mac:
            warm_library(library, self.host)
        self.check_revision()
        if rebuild_host:
            os.replace(dependency, self.host)
        os.replace(library, self.target)
        self.last_mode.write_text(self.mode)
        elapsed("Link", started)

    def needs_game_link(self):
        # Each watch request needs a distinct inode even for identical generated C.
        if self.watch or stale(self.target, *self.game_objects, self.host, "src/game.map"):
            return True
        return not self.last_mode.exists() or self.last_mode.read_text() != self.mode

    def link_host(self):
        library = BUILD / self.host.name
        if self.mac:
            flags = ["-install_name", "@loader_path/" + self.host.name]
        else:
            flags = ["-Wl,-soname," + self.host.name, "-ldl"]
        subprocess.run([*self.linker, self.bridge, self.archive, *flags, "-o", library], check=True)
        return library

    def link_game(self, dependency):
        library = BUILD / self.target.name
        # Keep each Spinel kernel and its GC globals private to its own module.
        if self.mac:
            flags = ["-Wl,-dead_strip", "-Wl,-exported_symbol,_spinel_game"]
        else:
            flags = ["-Wl,--version-script=src/game.map", "-Wl,-rpath,$ORIGIN"]
        if self.exporting:
            flags.extend(["-install_name", "@loader_path/" + self.target.name])
        subprocess.run([*self.linker, *self.game_objects, dependency, *flags, "-lm", "-o", library], check=True)
        return library

def stale(output, *inputs):
    if not output.exists():
        return True
    stamp = output.stat().st_mtime_ns
    return any(Path(p).stat().st_mtime_ns >= stamp for p in inputs)


def elapsed(label, started):
    if "--timing" in sys.argv:
        print(f"{label:<20} {(perf_counter() - started) * 1000:7.1f} ms", flush=True)


class CompileUnit:
    def __init__(self, output, source, args, *dependencies):
        self.output = output
        self.source = source
        self.args = args
        self.dependencies = dependencies

    @property
    def needs_build(self):
        return stale(self.output, self.source, *self.dependencies, *TOOLS)

    def compile(self):
        if not self.needs_build:
            return
        started = perf_counter()
        temp = self.output.with_suffix(self.output.suffix + ".tmp")
        subprocess.run([*self.args, "-c", self.source, "-o", temp], check=True)
        temp.replace(self.output)
        elapsed(self.output.name, started)

def spinel():
    flags = BUILD / "flags"
    inputs = ["build/entry.rb", "build/ruby-sources.sha256", "src/game.rb", "build/bindings.rb", "build/spinel.rbs", *TOOLS]
    if stale(flags, *inputs) or not all((BUILD / f"game.{suffix}").exists() for suffix in ("h", "c")):
        started = perf_counter()
        # Never reuse partial output after a compiler failure. A stable header
        # keeps the exception shim reusable across gameplay edits.
        stage = BUILD / "spinel"
        stage.mkdir(exist_ok=True)
        result = subprocess.run(["spinel", "build/entry.rb", "--rbs", "build/spinel.rbs", "-c", "-o", stage / "game.c",
                                 "--ext-init", "game_init", "--ext-entry", "Game.dispatch",
                                 "--print-build"], check=True, stdout=subprocess.PIPE, text=True)
        for name in ("game.c", "game.h"):
            update(BUILD / name, (stage / name).read_text())
        flags.write_text(result.stdout)
        elapsed("Spinel", started)
    options = [line.split()[1] for line in flags.read_text().splitlines()
               if line.startswith(("cflag ", "define "))]
    update(BUILD / "cflags", "\n".join(options))
    return options


def revision():
    # Spinel reads require_relative dependencies after generation. Detect even
    # edits reverted during compilation, before publishing or reusing its C.
    try:
        return {file: file.stat().st_ctime_ns for file in ruby_files()}
    except FileNotFoundError:
        return None

def warm_library(library, host):
    # First dlopen of a fresh inode costs ~100 ms on Apple Silicon. Pay it in
    # this short-lived build process before publication. No game_init here.
    import ctypes
    import tempfile
    with tempfile.TemporaryDirectory(dir=BUILD) as directory:
        candidate = Path(directory) / library.name
        os.link(library, candidate)
        (candidate.parent / host.name).symlink_to(host.resolve())
        ctypes.CDLL(str(candidate.resolve()))

if __name__ == "__main__":
    try:
        NativeBuild(Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3:]).main()
    except subprocess.CalledProcessError as error:
        sys.exit(error.returncode)
