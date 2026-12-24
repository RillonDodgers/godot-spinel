import subprocess


def run(project, *args, fps=60, display=False):
    driver = ["--resolution", "160x100"] if display else ["--headless"]
    result = subprocess.run(["mise", "exec", "--", "godot", *driver, "--path", str(project),
                             "--fixed-fps", str(fps), "--quit-after", "1800", *args],
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=60)
    if result.returncode or "ERROR:" in result.stdout or "PASS:" not in result.stdout:
        raise SystemExit(result.stdout)
    print(next(line for line in result.stdout.splitlines() if "PASS:" in line), flush=True)
