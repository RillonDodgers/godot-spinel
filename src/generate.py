"""Generate Spinel dispatch and matching Godot callback metadata."""
from pathlib import Path
import re
import sys

def update(path, text):
    file = Path(path)
    if not file.exists() or file.read_text() != text:
        file.write_text(text)

def generate():
    scripts = []
    for file in sorted(Path("demo").rglob("*.rb")):
        path = file.relative_to("demo")
        if path.parts[0] == "addons" or any(p.startswith(".") for p in path.parts):
            continue
        if not re.fullmatch(r"[a-zA-Z0-9_ /-]+\.rb", str(path)):
            sys.exit(f"{file}: unsupported script path")
        source = file.read_text()
        classes = re.findall(r"^\s*class\s+([A-Z]\w*)\s*<\s*Godot::(Control|SceneTree)\s*(?:#.*)?$", source, re.M)
        if len(classes) != 1:
            sys.exit(f"{file}: expected one Godot::Control or Godot::SceneTree class")
        name, base = classes[0]
        if any(name == s[1] for s in scripts):
            sys.exit(f"{file}: duplicate class {name}")
        methods = set(re.findall(r"^\s*def\s+(_\w+)\b", source, re.M))
        scripts.append((path, name, base, methods))

    lines = ['require_relative "../src/game"']
    lines.extend(f'require_relative "../demo/{p.with_suffix("")}"' for p, *_ in scripts)
    # Spinel marks global hashes as GC roots. Each attachment owns one entry.
    lines.extend(f"$instances_{i} = {{}}" for i in range(len(scripts)))
    lines += ["module Game", "  #: (Integer, Integer, Integer, Float) -> Integer",
              "  def self.dispatch(index, id, event, delta)", "    case index"]
    table = ["static const ScriptInfo scripts[] = {"]
    for i, (path, name, base, methods) in enumerate(scripts):
        start = "_initialize" if base == "SceneTree" else "_ready"
        slot = f"$instances_{i}[id]"
        lines += [f"    when {i}", "      case event", f"      when 0 then {slot} = {name}.new",
                  f"      when 1 then $instances_{i}.delete(id)"]
        if start in methods:
            lines.append(f"      when 2 then {slot}.{start}")
        if "_process" in methods:
            lines.append(f"      when 3 then {slot}._process(delta)")
        lines.append("      end")
        table.append(f'    {{"res://{path}", "{base}", "{start}", {int(start in methods)}, {int("_process" in methods)}}},')
    counts = " + ".join(f"$instances_{i}.length" for i in range(len(scripts)))
    lines += ["    end", "    0", "  end", "  def self.instance_count", "    " + (counts or "0"), "  end", "end"]
    update("build/entry.rb", "\n".join(lines) + "\n")
    update("build/scripts.inc", "\n".join(table + ["};", ""]))

if __name__ == "__main__":
    generate()
