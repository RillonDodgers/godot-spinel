import subprocess


def run(project, *args, fps=60, display=False):
    driver = ["--resolution", "160x100"] if display else ["--headless"]
    result = subprocess.run(["mise", "exec", "--", "godot", *driver, "--path", str(project),
                             "--fixed-fps", str(fps), "--quit-after", "1800", *args],
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=60)
    if result.returncode or "ERROR:" in result.stdout or "PASS:" not in result.stdout:
        raise SystemExit(result.stdout)
    print(next(line for line in result.stdout.splitlines() if "PASS:" in line), flush=True)


def compare_clean(root, script):
    """Compare the generated program and run the same Godot assertions twice."""
    from tools.project import DRIVER, build

    def program():
        return {name: (root / "build" / name).read_bytes() for name in (
            "compiled.rb", "entry.rb", "scripts.inc", "export_rules.inc", "game.c", "game.h",
            "bindings.rb", "bindings.inc", "bindings.rbs", "spinel.rbs")}

    incremental = program()
    run(root / "demo", "--script", script)
    subprocess.run([*DRIVER, "clean"], cwd=root, check=True)
    build(root, "Clean comparison")
    for name, content in program().items():
        assert incremental[name] == content, name
    run(root / "demo", "--script", script)
