"""Run from repository root after mise run build. See benchmarks/README.md."""
import argparse
from hashlib import sha256
import json
import math
from pathlib import Path
import shutil
import statistics
import subprocess
import tempfile
import time

from tools.project import DRIVER, copy_project

HERE = Path(__file__).resolve().parent
NET = Path("build/net").resolve()
OUT = Path("build/bench").resolve()

class Benchmark:
    def __init__(self, args):
        self.languages = args.languages
        self.args = args
        self.binaries = {}

    def main(self):
        OUT.mkdir(parents=True, exist_ok=True)
        self.results = self.metadata()
        with tempfile.TemporaryDirectory(dir=OUT) as temp:
            self.build_projects(Path(temp))
            self.run_rounds()
            if self.args.profile:
                self.measure("rb", profile=OUT / f"{self.args.name}.sample")
            if self.args.soak:
                self.soak()
        self.print_summary()

    def metadata(self):
        results = {
            "cpu": output("sysctl", "-n", "machdep.cpu.brand_string"),
            "os": output("sw_vers"),
            "spinel": output("spinel", "--version"),
            "compiler": output("cc", "--version"),
            "ref": output("git", "rev-parse", "HEAD"),
            "flags": "-O2 template_release arm64 --headless --fixed-fps 60",
            "runs": [],
            "bridge_sha256": sha256(Path("src/ruby.cpp").read_bytes()).hexdigest(),
        }
        if "cs" in self.languages:
            results["sdk"] = output("dotnet", "--version")
        return results

    def build_projects(self, directory):
        for language in self.languages:
            root = directory / language
            root.mkdir()
            self.binaries[language] = BenchmarkProject(root, language).build()

    def measure(self, language, profile=None, soak=False):
        return Measurement(self.binaries[language], language, soak).run(profile)

    def run_rounds(self):
        for i in range(self.args.runs):
            offset = i % len(self.languages)
            for language in self.languages[offset:] + self.languages[:offset]:
                self.record(self.measure(language))

    def record(self, run):
        tests = run["tests"]
        state = {name: test["state"] for name, test in tests.items()}
        if self.results.setdefault("checks", state) != state:
            raise ValueError(state)
        self.results["runs"].append(run)
        print(run["language"], {name: test["p50"] for name, test in tests.items()}, flush=True)
        (OUT / f"{self.args.name}.json").write_text(json.dumps(self.results))

    def soak(self):
        for language in self.languages:
            print("Soak", language, flush=True)
            data = self.measure(language, soak=True)
            (OUT / f"{self.args.name}-{language}-soak.json").write_text(json.dumps(data))

    def print_summary(self):
        for language in self.languages:
            runs = [r for r in self.results["runs"] if r["language"] == language]
            print(language, "median of process medians (us)")
            for name in self.results["checks"]:
                values = [r["tests"][name]["p50"] for r in runs]
                print(name, statistics.median(values), min(values), max(values))

    @classmethod
    def from_command_line(cls):
        parser = argparse.ArgumentParser()
        parser.add_argument("--languages", nargs="+", choices=["rb", "gd", "cs"],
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
        return cls(args)

def output(*cmd):
    return subprocess.check_output(cmd, text=True).strip()

class BenchmarkProject:
    def __init__(self, root, language):
        self.root = root
        self.language = language
        self.project = copy_project(root)
        self.engine = output("mise", "which", "godot")

    def build(self):
        self.configure()
        if self.language == "rb":
            subprocess.run([*DRIVER, "editor"], cwd=self.root, check=True)
        elif self.language == "cs":
            self.build_dotnet()
        return self.export()

    def configure(self):
        config = self.project / "project.godot"
        settings = config.read_text().replace("platformer.tscn", "Driver.tscn")
        self.adapt_scenes()
        if self.language == "rb":
            self.instrument_gc()
        else:
            self.remove_ruby()
            settings = settings.replace('enabled=PackedStringArray("res://addons/godot_spinel/plugin.cfg")', '')
        self.install_fixtures()
        if self.language == "cs":
            settings = self.configure_dotnet(settings)
        config.write_text(settings)

    def adapt_scenes(self):
        for path in self.project.glob("*.tscn"):
            if path.stem not in ("platformer", "platform", "coin", "hazard", "section"):
                path.unlink()
            elif self.language == "rb" and path.stem == "platformer":
                # Keep the same coin-only workload as the GDScript and C# fixtures.
                path.write_text(path.read_text().replace('script = ExtResource("2_world")',
                                                         'script = ExtResource("2_world")\nspawn_ingots = false'))
            elif self.language != "rb":
                scene = path.read_text()
                for old in ("coin", "hazard", "platform_player", "platformer"):
                    new = old.title().replace("_", "")
                    scene = scene.replace(f"{old}.rb", f"{new}.{self.language}")
                path.write_text(scene)

    def instrument_gc(self):
        # Read the runtime's existing totals once, before the unload collection.
        gc = self.root / "src/module_gc.c"
        gc.write_text(gc.read_text().replace("    // The generated", '''
    fprintf(stderr, "GCSTAT %llu %llu %.0f\\n", sp_gc_stat_collections,
            sp_gc_stat_fulls, sp_gc_stat_seconds * 1e6);
    // The generated'''))

    def remove_ruby(self):
        shutil.rmtree(self.project / "addons")
        for path in self.project.rglob("*.rb*"):
            path.unlink()

    def install_fixtures(self):
        language = self.language
        project = self.project
        shutil.copytree(HERE / language, project, dirs_exist_ok=True)
        shutil.copy(HERE / "driver.gd", project)
        for name in ("Driver", "Listener", "Tick", "KernelBench"):
            base = "Node" if name == "Driver" else "Node2D"
            script = "driver.gd" if name == "Driver" else f"{name}.{language}"
            (project / (name + ".tscn")).write_text(f'''[gd_scene format=3]
[ext_resource type="Script" path="res://{script}" id="1"]
[node name="{name}" type="{base}"]
script = ExtResource("1")
''')

    def configure_dotnet(self, settings):
        app = NET / "Godot_mono.app/Contents"
        self.engine = app / "MacOS/Godot"
        packages = app / "Resources/GodotSharp/Tools/nupkgs"
        (self.root / "NuGet.Config").write_text(f'''<configuration><packageSources>
<add key="godot" value="{packages}"/></packageSources></configuration>''')
        settings = settings.replace('"4.8",', '"4.8", "C#",')
        settings += '\n[dotnet]\nproject/assembly_name="Bench"\n[autoload]\nStatsObserver="*res://Stats.cs"\n'
        with (self.project / "export_presets.cfg").open("a") as f:
            print(f'custom_template/release="{NET}/macos.zip"', file=f)
        return settings

    def build_dotnet(self):
        subprocess.run(["dotnet", "new", "sln", "-n", "Bench", "--format", "sln"], cwd=self.project, check=True)
        subprocess.run(["dotnet", "sln", "add", "Bench.csproj"], cwd=self.project, check=True)
        subprocess.run(["dotnet", "build", "Bench.csproj"], cwd=self.project, check=True)

    def export(self):
        project = self.project
        dest = self.root / "Bench.app"
        args = ["--export-release", "macOS", dest]
        log = subprocess.run(
            [self.engine, "--headless", "--path", project, *args], cwd=project,
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=240
        )
        errors = [line for line in log.stdout.splitlines() if "ERROR:" in line]
        if log.returncode:
            raise RuntimeError(log.stdout)
        if self.language == "cs" and len(errors) == 1 and errors[0].startswith(
            "ERROR: Export .NET Project: Failed to build project."
        ):
            self.publish_dotnet(dest)
        elif errors:
            raise RuntimeError(log.stdout)
        if self.language == "rb" and "optimized gameplay ready" not in log.stdout:
            raise RuntimeError(log.stdout)
        return next((dest / "Contents/MacOS").iterdir())

    def publish_dotnet(self, dest):
        # The macOS editor can select an older SDK ahead of PATH.
        print("Publishing managed payload with PATH SDK", flush=True)
        data = dest / "Contents/Resources/data_Bench_macos_arm64"
        subprocess.run(["dotnet", "publish", "Bench.csproj", "-c", "ExportRelease",
                        "-r", "osx-arm64", "--self-contained", "true",
                        "-p:GodotTargetPlatform=macos", "-o", data], cwd=self.project, check=True)

class Measurement:
    def __init__(self, binary, language, soak=False):
        self.binary = binary
        self.language = language
        self.soak = soak

    def run(self, profile=None):
        rss = []
        with tempfile.TemporaryFile() as stdout, tempfile.TemporaryFile() as stderr:
            start = time.monotonic()
            cmd = [self.binary, "--headless", "--fixed-fps", "60", "--quit-after"]
            cmd += ["365000", "--", "--soak"] if self.soak else ["21000"]
            with subprocess.Popen(cmd, stdout=stdout, stderr=stderr) as proc:
                if profile:
                    subprocess.run(["sample", str(proc.pid), "4", "1", "-file", profile], check=True)
                self.monitor(proc, start, rss)
            stdout.seek(0)
            stderr.seek(0)
            log = stdout.read().decode() + "\n" + stderr.read().decode()
        if proc.returncode or any(flag in log for flag in ("ERROR:", "INVALID", "Ruby error")):
            raise RuntimeError(log[:3000] + log[-1000:])
        return self.parse(log, rss)

    def monitor(self, proc, start, rss):
        while proc.poll() is None:
            elapsed = time.monotonic() - start
            if elapsed > 90:
                proc.kill()
                raise TimeoutError(self.language)
            value = subprocess.run(["ps", "-o", "rss=", "-p", str(proc.pid)],
                                   capture_output=True, text=True).stdout.strip()
            if value:
                rss.append([round(elapsed, 3), int(value)])
            time.sleep(.1)

    def parse(self, log, rss):
        record = {"language": self.language, "rss_seconds_kib": rss, "tests": {}}
        for line in log.splitlines():
            if line.startswith("Godot Engine"):
                record["engine"] = line
            if line.startswith("BEGIN "):
                record["startup_us"] = int(line.split()[1])
            if line.startswith("GCSTAT "):
                record["collections"], record["full"], record["gc_us"] = map(int, line.split()[1:])
            if line.startswith("DATA "):
                test = json.loads(line[5:])
                self.summarize(test)
                key = test.pop("name")
                if self.soak:
                    key += str(len(record["tests"]))
                record["tests"][key] = test
        expected = 20 if self.soak else 10
        missing_gc = self.language != "gd" and "gc_us" not in record
        if len(record["tests"]) != expected or "startup_us" not in record or missing_gc:
            raise ValueError(log[:2000] + log[-500:])
        return record

    def summarize(self, test):
        sample = sorted(test["us"][test["warm"]:])
        test["elapsed_us"] = sum(sample)
        test["per_second"] = test["units"] * len(sample) * 1e6 / test["elapsed_us"]
        for pct in (50, 95, 99):
            test[f"p{pct}"] = sample[math.ceil(len(sample) * pct / 100) - 1]

if __name__ == "__main__":
    Benchmark.from_command_line().main()
