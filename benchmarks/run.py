"""Run from repository root after ./build.sh. See benchmarks/README.md."""
import argparse
from hashlib import sha256
import json
import math
from pathlib import Path
import shutil
import statistics
import subprocess
import sys
import tempfile
import time

sys.path.insert(0, "tests")
from check_iteration import copy_project

HERE = Path(__file__).resolve().parent
NET = Path("build/net").resolve()
OUT = Path("build/bench").resolve()


def output(*cmd):
    return subprocess.check_output(cmd, text=True).strip()


def prepare(root, lang):
    project = copy_project(root)
    if lang == "rb84":
        # The bridge is the only production file changed in 8.5. Use
        # identical gameplay, compiler and fixtures for both builds.
        (root / "src/ruby.cpp").write_bytes(subprocess.check_output(
            ["git", "show", "16fe44e:src/ruby.cpp"]))
        lang = "rb"
    engine = output("mise", "which", "godot")
    config = project / "project.godot"
    settings = config.read_text().replace("platformer.tscn", "Driver.tscn")
    for path in project.glob("*.tscn"):
        if path.stem in ("main", "player"):
            path.unlink()
            continue
        for old in ("coin", "hazard", "platform_player", "platformer"):
            if lang != "rb":
                new = old.title().replace("_", "")
                path.write_text(path.read_text().replace(old + ".rb", new + "." + lang))
    if lang == "rb":
        # Read the runtime's existing totals once, before the unload collection.
        gc = root / "src/module_gc.c"
        gc.write_text(gc.read_text().replace("    // The generated", '''
    fprintf(stderr, "GCSTAT %llu %llu %.0f\\n", sp_gc_stat_collections,
            sp_gc_stat_fulls, sp_gc_stat_seconds * 1e6);
    // The generated'''))
    else:
        shutil.rmtree(project / "addons")
        for path in project.rglob("*.rb*"):
            path.unlink()
        settings = settings.replace('enabled=PackedStringArray("res://addons/godot_spinel/plugin.cfg")', '')
    shutil.copytree(HERE / lang, project, dirs_exist_ok=True)
    shutil.copy(HERE / "driver.gd", project)
    for name in ("Driver", "Listener", "Tick", "KernelBench"):
        base, script = ("Node", "driver.gd") if name == "Driver" else ("Node2D", name + "." + lang)
        (project / (name + ".tscn")).write_text(f'''[gd_scene format=3]
[ext_resource type="Script" path="res://{script}" id="1"]
[node name="{name}" type="{base}"]
script = ExtResource("1")
''')
    if lang == "cs":
        app = NET / "Godot_mono.app/Contents"
        engine = app / "MacOS/Godot"
        packages = app / "Resources/GodotSharp/Tools/nupkgs"
        (root / "NuGet.Config").write_text(f'''<configuration><packageSources>
<add key="godot" value="{packages}"/></packageSources></configuration>''')
        settings = settings.replace('"4.8",', '"4.8", "C#",')
        settings += '\n[dotnet]\nproject/assembly_name="Bench"\n[autoload]\nStatsObserver="*res://Stats.cs"\n'
        with (project / "export_presets.cfg").open("a") as f:
            print(f'custom_template/release="{NET}/macos.zip"', file=f)
    config.write_text(settings)
    if lang == "rb":
        subprocess.run(["./build.sh", "--editor"], cwd=root, check=True)
    if lang == "cs":
        subprocess.run(["dotnet", "new", "sln", "-n", "Bench", "--format", "sln"], cwd=project, check=True)
        subprocess.run(["dotnet", "sln", "add", "Bench.csproj"], cwd=project, check=True)
        subprocess.run(["dotnet", "build", "Bench.csproj"], cwd=project, check=True)
    dest = root / "Bench.app"
    args = ["--export-release", "macOS", dest]
    log = subprocess.run([engine, "--headless", "--path", project, *args], cwd=project,
                         stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=240)
    # The macOS .NET editor can select /usr/local/share/dotnet ahead
    # of PATH. Recover only the failed publish in an otherwise valid pack.
    errors = [line for line in log.stdout.splitlines() if "ERROR:" in line]
    if (lang == "cs" and not log.returncode and len(errors) == 1
            and errors[0].startswith("ERROR: Export .NET Project: Failed to build project.")):
        print("Publishing managed payload with PATH SDK", flush=True)
        data = dest / "Contents/Resources/data_Bench_macos_arm64"
        subprocess.run(["dotnet", "publish", "Bench.csproj", "-c", "ExportRelease",
                        "-r", "osx-arm64", "--self-contained", "true",
                        "-p:GodotTargetPlatform=macos", "-o", data], cwd=project, check=True)
    elif log.returncode or errors:
        raise RuntimeError(log.stdout)
    if lang == "rb" and "optimized gameplay ready" not in log.stdout:
        raise RuntimeError(log.stdout)
    return next((dest / "Contents/MacOS").iterdir())


def measure(binary, lang, profile=None, soak=False):
    rss = []
    with tempfile.TemporaryFile() as stdout, tempfile.TemporaryFile() as stderr:
        start = time.monotonic()
        cmd = [binary, "--headless", "--fixed-fps", "60", "--quit-after"]
        cmd += ["365000", "--", "--soak"] if soak else ["21000"]
        with subprocess.Popen(cmd, stdout=stdout, stderr=stderr) as proc:
            if profile:
                subprocess.run(["sample", str(proc.pid), "4", "1", "-file", profile], check=True)
            while proc.poll() is None:
                elapsed = time.monotonic() - start
                if elapsed > 90:
                    proc.kill()
                    raise TimeoutError(lang)
                value = subprocess.run(["ps", "-o", "rss=", "-p", str(proc.pid)],
                                       capture_output=True, text=True).stdout.strip()
                if value:
                    rss.append([round(elapsed, 3), int(value)])
                time.sleep(.1)
        stdout.seek(0)
        stderr.seek(0)
        log = stdout.read().decode() + "\n" + stderr.read().decode()
    if proc.returncode or any(flag in log for flag in ("ERROR:", "INVALID", "Ruby error")):
        raise RuntimeError(log[:3000] + log[-1000:])
    record = {"language": lang, "rss_seconds_kib": rss, "tests": {}}
    for line in log.splitlines():
        if line.startswith("Godot Engine"):
            record["engine"] = line
        if line.startswith("BEGIN "):
            record["startup_us"] = int(line.split()[1])
        if line.startswith("GCSTAT "):
            record["collections"], record["full"], record["gc_us"] = map(int, line.split()[1:])
        if line.startswith("DATA "):
            test = json.loads(line[5:])
            sample = test["us"][test["warm"]:]
            test["elapsed_us"] = sum(sample)
            test["per_second"] = test["units"] * len(sample) * 1e6 / sum(sample)
            for pct in (50, 95, 99):
                test[f"p{pct}"] = sorted(sample)[math.ceil(len(sample) * pct / 100) - 1]
            key = test.pop("name")
            if soak:
                key += str(len(record["tests"]))
            record["tests"][key] = test
    if (len(record["tests"]) != (20 if soak else 10) or "startup_us" not in record or
            (lang != "gd" and "gc_us" not in record)):
        raise ValueError(log[:2000] + log[-500:])
    return record


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--languages", nargs="+", choices=["rb84", "rb", "gd", "cs"],
                        default=["rb", "gd", "cs"] if (NET / "macos.zip").exists() else ["rb", "gd"])
    parser.add_argument("--runs", type=int, default=5)
    parser.add_argument("--name", default="results")
    parser.add_argument("--profile", action="store_true")
    parser.add_argument("--soak", action="store_true")
    args = parser.parse_args()
    if args.profile and "rb" not in args.languages:
        parser.error("--profile requires rb")
    if len(set(args.languages)) != len(args.languages):
        parser.error("Specify each language once")
    if args.runs < 1 or Path(args.name).name != args.name:
        parser.error("Specify a positive process count and a simple output name")
    OUT.mkdir(parents=True, exist_ok=True)
    results = {"cpu": output("sysctl", "-n", "machdep.cpu.brand_string"),
               "os": output("sw_vers"), "spinel": output("spinel", "--version"),
               "compiler": output("cc", "--version"), "ref": output("git", "rev-parse", "HEAD"),
               "flags": "-O2 template_release arm64 --headless --fixed-fps 60", "runs": []}
    results["bridge_sha256"] = sha256(Path("src/ruby.cpp").read_bytes()).hexdigest()
    if "cs" in args.languages:
        results["sdk"] = output("dotnet", "--version")
    with tempfile.TemporaryDirectory(dir=OUT) as temp:
        binaries = {}
        for lang in args.languages:
            root = Path(temp) / lang
            root.mkdir()
            binaries[lang] = prepare(root, lang)
        for i in range(args.runs):
            offset = i % len(args.languages)
            for lang in args.languages[offset:] + args.languages[:offset]:
                run = measure(binaries[lang], lang)
                state = {k: v["state"] for k, v in run["tests"].items()}
                if results.setdefault("checks", state) != state:
                    raise ValueError(state)
                results["runs"].append(run)
                print(lang, {k: v["p50"] for k, v in run["tests"].items()}, flush=True)
                (OUT / (args.name + ".json")).write_text(json.dumps(results, indent=None))
        if args.profile:
            measure(binaries["rb"], "rb", OUT / (args.name + ".sample"))
        if args.soak:
            for lang in args.languages:
                print("Soak", lang, flush=True)
                data = measure(binaries[lang], lang, soak=True)
                (OUT / f"{args.name}-{lang}-soak.json").write_text(json.dumps(data))
    for lang in args.languages:
        runs = [r for r in results["runs"] if r["language"] == lang]
        print(lang, "median of process medians (us)")
        for k in results["checks"]:
            values = [r["tests"][k]["p50"] for r in runs]
            print(k, statistics.median(values), min(values), max(values))


if __name__ == "__main__":
    main()
