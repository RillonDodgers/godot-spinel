"""Profile Apple Silicon compilation in disposable projects after mise run build."""
import argparse
import json
import math
import os
from pathlib import Path
import platform
import re
import shutil
from statistics import median
import subprocess
import tempfile
from time import perf_counter, sleep, time

from tools.project import DRIVER, FIXTURES, copy_project


def output(*args):
    return subprocess.check_output(args, text=True).strip()


def summary(rows):
    result = {}
    for key in sorted(set().union(*rows)):
        samples = sorted(row.get(key, 0) for row in rows)
        result[key] = [round(median(samples), 2), round(samples[math.ceil(.95 * len(samples)) - 1], 2)]
    return result


def rss(report):
    return int(re.search(r"(\d+)\s+maximum resident set size", report)[1])


def play(root, env, samples):
    project = root / "demo"
    addon = project / "addons/godot_spinel"
    shutil.copyfile("tests/reload/editor.gd", addon / "editor.gd")
    shutil.copyfile("benchmarks/tick.gd", addon / "tick.gd")
    config = addon / "plugin.cfg"
    config.write_text(config.read_text().replace("plugin.gd", "editor.gd"))
    with (project / "project.godot").open("a") as config:
        config.write('\n[autoload]\nObserver="*res://addons/godot_spinel/tick.gd"\n'
                     '\n[editor]\nrun/main_run_args="--headless"\n')
    # Timestamp the actual debugger request in this disposable plugin only.
    plugin = addon / "plugin.gd"
    request = "debugger_plugin.reload_game(digest)"
    assert request in plugin.read_text()
    plugin.write_text(plugin.read_text().replace(request,
        'print("REQUEST ", Time.get_unix_time_from_system() * 1000)\n\t\t\t' + request))
    player = project / "platform_player.rb"
    source = player.read_text()
    state = project / ".godot"
    ticks = state / "ticks"
    log = root / "play.log"
    rows = []
    with log.open("w") as stream:
        editor = subprocess.Popen(["mise", "exec", "--", "godot", "--headless", "--editor", "--path", project],
                                  env=env, stdout=stream, stderr=subprocess.STDOUT)
        try:
            for i in range(samples + 1):
                if i:
                    saved = time() * 1000
                    player.write_text(source.replace("* speed", f"* speed * {i + 1}.0"))
                deadline = perf_counter() + 25
                while not ticks.exists() or ticks.read_text().count("\n") <= i:
                    assert editor.poll() is None and perf_counter() < deadline, log.read_text()
                    sleep(.005)
                tick, pid, scene, velocity = json.loads(ticks.read_text().splitlines()[i])
                assert velocity == 360 * (i + 1), (i, velocity)
                if i:
                    assert pid == first and scene != previous
                    rows.append({"save_to_tick": tick - saved})
                else:
                    first = pid
                previous = scene
        finally:
            (state / "stop").touch()
            try:
                editor.wait(timeout=10)
            except subprocess.TimeoutExpired:
                editor.kill()
                editor.wait()
    output = log.read_text()
    assert editor.returncode == 0 and "ERROR:" not in output, output
    requests = re.findall(r"REQUEST ([\d.]+)", output)
    assert len(requests) == samples, output
    for row, request, line in zip(rows, requests, ticks.read_text().splitlines()[1:]):
        row["restart"] = json.loads(line)[0] - float(request)
    player.write_text(source)
    return rows


def compare(root, profile, samples, extra):
    project = copy_project(root, clean_cpp=True)
    for name in ("signal_probe.rb", "check_platformer.gd"):
        shutil.copy2(FIXTURES / name, project)
    cache = root / "build"
    addon = project / "addons/godot_spinel"
    for i in range(extra):
        (project / f"extra_{i}.rb").write_text(
            f"class Extra{i} < Godot::Node2D\n  def _physics_process(delta)\n"
            "    self.position = Godot::Vector2.new(position.x + delta, position.y)\n  end\nend\n")
    # Measure just the compiler, excluding SCons, Clang and the running game.
    wrapper = root / "spinel"
    wrapper.write_text(f'#!/bin/sh\nexec /usr/bin/time -l -o build/rss "{shutil.which("spinel")}" "$@"\n')
    wrapper.chmod(0o755)
    env = dict(os.environ, SPINEL_PROFILE=profile, PATH=f"{root}:{os.environ['PATH']}")
    print(profile, extra, flush=True)
    data = {"coverage": subprocess.check_output([*DRIVER, "coverage"], cwd=root, env=env, text=True)}

    def build(mode="editor"):
        report = cache / "rss"
        report.unlink(missing_ok=True)
        start = perf_counter()
        log = subprocess.check_output([*DRIVER, mode, "--timing"], cwd=root, env=env, text=True)
        row = {"wall": round((perf_counter() - start) * 1000, 2)}
        for label, value in re.findall(r"^(.+?) +([\d.]+) ms$", log, re.M):
            row[label] = float(value)
        if report.exists():
            row["compiler_bytes"] = rss(report.read_text())
        return row

    def record(name, rows):
        data[name] = rows
        stats = summary(rows)
        data.setdefault("median_p95", {})[name] = stats
        print(name, stats, flush=True)

    record("clean", [build()])
    data["scripts"] = (cache / "scripts.inc").read_text().count("res://")
    data["input_bytes"] = {p.name: p.stat().st_size for p in (cache / "bindings.rb", cache / "compiled.rb")
                           if p.exists()}
    files = [*cache.glob("*.o"), *cache.glob("bindings.*"), cache / "binding-names.json",
             cache / "profile.json", cache / "flags", *cache.glob("*.sha256"), *cache.glob("*.rb"), *addon.glob("lib*.dylib")]
    stamps = {p: p.stat().st_mtime_ns for p in files}
    warm = [build() for _ in range(samples)]
    assert not any("Spinel" in row or "Link" in row or any(k.endswith((".o", ".pch")) for k in row)
                   for row in warm), warm
    record("unchanged", warm)
    assert all(p.stat().st_mtime_ns == stamp for p, stamp in stamps.items())
    data["sizes"] = {p.name: p.stat().st_size for p in addon.glob("lib*.dylib")}
    godot = output("mise", "which", "godot")
    subprocess.run([godot, "--headless", "--path", project, "--import"], check=True)
    result = subprocess.run(["/usr/bin/time", "-l", godot, "--headless", "--path", project,
                             "--fixed-fps", "60", "--script", "check_platformer.gd"],
                            capture_output=True, text=True, check=True)
    assert "PASS:" in result.stdout and "ERROR:" not in result.stderr, result
    data["godot_bytes"] = rss(result.stderr)
    player = project / "platform_player.rb"
    helper = project / "lib/movement.rb"
    record("play", play(root, env, samples))
    build()
    for label, path, old, new in (("gameplay", player, "* speed", "* speed * 1.5"),
                                  ("helper", helper, "120.0", "140.0"),
                                  ("default", player, "360.0", "380.0")):
        source = path.read_text()
        assert old in source
        rows = []
        for i in range(samples):
            path.write_text(source if i % 2 else source.replace(old, new))
            row = build()
            assert "Spinel" in row and "Link" in row and "ruby.o" not in row, row
            rows.append(row)
        record(label, rows)
        if samples % 2:
            path.write_text(source)
            build()
    for path in (cache / "ruby.o", addon / "libspinel.dylib", cache / "binding-names.json"):
        assert path.stat().st_mtime_ns == stamps[path], path
    player.write_text(player.read_text().replace("* speed", "* speed * 1.25"))
    record("release", [build("release")])
    data["release_sizes"] = {p.name: p.stat().st_size for p in (addon / ".export").glob("lib*.dylib")}
    return data


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--samples", type=int, default=6)
    parser.add_argument("--extra", type=int, nargs="+", default=[0, 32])
    parser.add_argument("--output", type=Path, default=Path("build/profiles.json"))
    args = parser.parse_args()
    if args.samples < 1 or min(args.extra) < 0:
        parser.error("Use positive samples and nonnegative script counts")
    report = dict(machine=platform.platform(), cpu=output("sysctl", "-n", "machdep.cpu.brand_string"),
                  memory=output("sysctl", "-n", "hw.memsize"), python=platform.python_version(),
                  godot=output("mise", "exec", "--", "godot", "--version"), spinel=output("spinel", "--version"),
                  cc=output("cc", "--version"), samples=args.samples,
                  mise=output("mise", "--version"), godot_cpp=output("git", "-C", "build/cpp", "rev-parse", "HEAD")
                  if Path("build/cpp/.git").exists() else Path("build/cpp/.revision").read_text().strip(),
                  cache="fresh objects per project, local API, runtime and godot-cpp sources, warm edits")
    print(report, "Times in ms, pairs are median and p95", flush=True)
    for extra in args.extra:
        for name in ("demo", "expanded"):
            with tempfile.TemporaryDirectory() as tmp:
                report[f"{name}+{extra}"] = compare(Path(tmp), name, args.samples, extra)
                args.output.write_text(json.dumps(report, indent=2) + "\n")


if __name__ == "__main__":
    main()
