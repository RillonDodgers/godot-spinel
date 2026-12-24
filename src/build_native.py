"""Build independent native units, publishing only a completely linked extension."""
from pathlib import Path
import os
import subprocess
import sys
from time import perf_counter

from generate import generate, update

BUILD = Path("build")
RUNTIME = BUILD / "runtime/lib"
BRIDGE = ["-std=c++17", "-O2", "-fPIC", "-fvisibility=hidden", "-DDEBUG_ENABLED",
          "-DDEBUG_METHODS_ENABLED", "-Ibuild/cpp/gen/include", "-Ibuild/cpp/include",
          "-Ibuild/cpp/gdextension", "-Ibuild"]
TOOLS = ["build.sh", __file__]


def stale(output, *inputs):
    if not output.exists():
        return True
    stamp = output.stat().st_mtime_ns
    return any(Path(p).stat().st_mtime_ns >= stamp for p in inputs)


def elapsed(label, started):
    if "--timing" in sys.argv:
        print(f"{label:<20} {(perf_counter() - started) * 1000:7.1f} ms", flush=True)


def compile_unit(output, source, args, *dependencies):
    if not stale(output, source, *dependencies, *TOOLS):
        return
    started = perf_counter()
    temp = output.with_suffix(output.suffix + ".tmp")
    subprocess.run([*args, "-c", source, "-o", temp], check=True)
    temp.replace(output)
    elapsed(output.name, started)


def spinel():
    flags = BUILD / "flags"
    inputs = ["build/entry.rb", "build/ruby-sources.sha256", "src/game.rb", "build/bindings.rb", *TOOLS]
    if stale(flags, *inputs) or not all((BUILD / f"game.{suffix}").exists() for suffix in ("h", "c")):
        started = perf_counter()
        # Never reuse partial output after a compiler failure. A stable header
        # keeps the exception shim reusable across gameplay edits.
        stage = BUILD / "spinel"
        stage.mkdir(exist_ok=True)
        result = subprocess.run(["spinel", "build/entry.rb", "-c", "-o", stage / "game.c",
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


def build(archive, target):
    started = perf_counter()
    generate()
    elapsed("Generation", started)
    editor = "--editor" in sys.argv
    mode = "editor" if editor else "optimized"
    game = BUILD / f"game-{mode}.o"
    bridge = BUILD / "ruby.o"
    scripts = BUILD / "scripts.o"
    runtime = BUILD / "runtime.o"
    collector = BUILD / "module_gc.o"
    host = target.with_name("libspinel" + target.suffix)
    rt = RUNTIME / "libspinel_rt_pic.a"

    # Compiling script metadata no longer pulls in any Godot headers.
    native = [
        (collector, "src/module_gc.c", ["cc", "-O2", "-ffp-contract=off", "-fPIC", "-Ibuild/runtime/lib",
                                        "-Ibuild/runtime/lib/regexp", "-Ibuild/runtime/lib/regexp/shim"],
         RUNTIME / "sp_gc.c", rt),
        (bridge, "src/ruby.cpp", ["c++", *BRIDGE], "src/scripts.h",
         "build/bindings.inc", "build/export_rules.inc", archive),
        (scripts, "src/module.cpp", ["c++", "-std=c++17", "-Ibuild", "-fPIC", "-fvisibility=hidden"],
         "build/scripts.inc", "src/scripts.h"),
    ]

    def gameplay():
        flags = ["cc", "-fPIC", *spinel(), "-Ibuild", "-Ibuild/runtime/lib",
                 "-Ibuild/runtime/lib/regexp", "-Wno-comment", "-Wno-unused-value"]
        compile_unit(runtime, "src/runtime.c", [*flags, "-O2"], "build/game.h", "build/cflags", rt)
        flags.append("-O0" if editor else "-O2")
        deps = ["build/cflags", rt]
        if sys.platform == "darwin":
            flags.append("-Wno-parentheses-equality")
        if editor and sys.platform == "darwin":
            # Apple Clang can reuse the large Spinel kernel header on every edit.
            pch = BUILD / "game.pch"
            flags.append("-DSPINEL_EXT_KERNEL=1")
            compile_unit(pch, RUNTIME / "spinel_rt.h", [*flags, "-x", "c-header"], *deps)
            flags.extend(["-include-pch", str(pch)])
            deps.append(pch)
        compile_unit(game, "build/game.c", flags, *deps)

    pending = [unit for unit in native if stale(unit[0], unit[1], *unit[3:], *TOOLS)]
    if pending:
        from concurrent.futures import ThreadPoolExecutor
        with ThreadPoolExecutor(max_workers=len(pending)) as pool:
            jobs = [pool.submit(compile_unit, *unit) for unit in pending]
            gameplay()
            for job in jobs:
                job.result()
    else:
        gameplay()

    last = BUILD / "linked-mode"
    mac = sys.platform == "darwin"
    link = ["c++", "-dynamiclib"] if mac else ["c++", "-shared", "-Wl,-z,defs"]
    host_flags = ["-install_name", "@loader_path/" + host.name] if mac else ["-Wl,-soname," + host.name, "-ldl"]
    # Keep each Spinel kernel and its GC globals private to its own module.
    game_flags = (["-Wl,-dead_strip", "-Wl,-exported_symbol,_spinel_game"] if mac else
                  ["-Wl,--version-script=src/game.map", "-Wl,-rpath,$ORIGIN"])
    rebuild_host = stale(host, bridge, archive)
    if rebuild_host or stale(target, scripts, runtime, collector, game, rt, host, "src/game.map") or not last.exists() or last.read_text() != mode:
        start_link = perf_counter()
        # Stage both links before touching either installed library.
        dependency = host
        if rebuild_host:
            dependency = BUILD / host.name
            subprocess.run([*link, bridge, archive, *host_flags, "-o", dependency], check=True)
        library = BUILD / target.name
        subprocess.run([*link, scripts, runtime, collector, game, rt, dependency, *game_flags, "-lm", "-o", library], check=True)
        if rebuild_host:
            os.replace(dependency, host)
        os.replace(library, target)
        last.write_text(mode)
        elapsed("Link", start_link)
    elapsed("Native build total", started)


if __name__ == "__main__":
    try:
        build(Path(sys.argv[1]), Path(sys.argv[2]))
    except subprocess.CalledProcessError as error:
        sys.exit(error.returncode)
