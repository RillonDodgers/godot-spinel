"""Generate Spinel dispatch and matching Godot callback metadata."""
from hashlib import sha256
from pathlib import Path
import re
import sys
from bindings import BASES, RESERVED, generate_bindings
from exports import parse_exports

def update(path, text):
    file = Path(path)
    if not file.exists() or file.read_text() != text:
        file.write_text(text)

def generate():
    reserved = generate_bindings(update)
    scripts = []
    sources = sha256()
    for file in sorted(Path("demo").rglob("*.rb")):
        path = file.relative_to("demo")
        if path.parts[0] == "addons" or any(p.startswith(".") for p in path.parts):
            continue
        source = file.read_text()
        # Include helpers and paths so edits, deletions and renames invalidate the build.
        sources.update(str(path).encode() + b"\0" + source.encode() + b"\0")
        classes = re.findall(r"^[ \t]*class[ \t]+([A-Z]\w*)[ \t]*<[ \t]*Godot::(\w+)\b", source, re.M)
        if not classes:
            continue
        if not re.fullmatch(r"[a-zA-Z0-9_ /-]+\.rb", str(path)):
            sys.exit(f"{file}: unsupported script path")
        if len(classes) != 1 or classes[0][1] not in BASES:
            sys.exit(f"{file}: expected one Godot subclass from {BASES}")
        name, base = classes[0]
        if any(name == s[1] for s in scripts):
            sys.exit(f"{file}: duplicate class {name}")
        methods = set(re.findall(r"^\s*def\s+(_\w+)\b", source, re.M))
        try:
            exports = parse_exports(source, file, RESERVED | reserved[base])
        except ValueError as error:
            sys.exit(str(error))
        if exports and base == "SceneTree":
            sys.exit(f"{file}: exports require an attached node")
        scripts.append((path, name, base, methods, exports))

    update("build/ruby-sources.sha256", sources.hexdigest() + "\n")
    lines = ['require_relative "./bindings"', 'require_relative "../src/game"']
    lines.extend(f'require_relative "../demo/{p.with_suffix("")}"' for p, *_ in scripts)
    for i, (_, name, _, _, exports) in enumerate(scripts):
        if exports:
            lines.append(f"class {name}")
            for slot, prop in enumerate(exports):
                lines.extend(prop.accessors(i, slot))
            lines.append("end")
    # Spinel marks global hashes as GC roots. Each attachment owns one entry.
    lines.extend(f"$instances_{i} = {{}}" for i in range(len(scripts)))
    lines += ["$node_scripts = {}", "module Game", "  #: (Integer, Integer, Integer, Float, Integer, Integer) -> Integer",
              "  def self.dispatch(index, id, event, delta, token, argument)", "    case index"]
    if not scripts:
        lines.append("    when -1 then nil")
    table = ["static const ScriptInfo scripts[] = {"]
    for i, (path, name, base, methods, exports) in enumerate(scripts):
        start = "_initialize" if base == "SceneTree" else "_ready"
        slot = f"$instances_{i}[id]"
        bind = ".__bind(Godot.gs_current_id)" if base != "SceneTree" else ""
        lines += [f"    when {i}", "      case event", f"      when 0 then {slot} = {name}.new{bind}"]
        if bind:
            lines.append(f"        $node_scripts[Godot.gs_current_id] = {slot}")
        lines.append(f"      when 1 then $instances_{i}.delete(id)")
        if bind:
            lines.append("        $node_scripts.delete(Godot.gs_current_id)")
            lines.append(f"      when 5 then {slot}.__emit(token, argument)")
        if start in methods:
            lines.append(f"      when 2 then {slot}.{start}")
        if "_process" in methods:
            lines.append(f"      when 3 then {slot}._process(delta)")
        if "_physics_process" in methods:
            lines.append(f"      when 4 then {slot}._physics_process(delta)")
        lines.append("      end")
        defaults = ", ".join(prop.cpp() for prop in exports)
        factory = f"[]() {{ return std::vector<Export>{{{defaults}}}; }}" if exports else "nullptr"
        table.append(f'    {{"res://{path}", "{base}", "{start}", {int(start in methods)}, {int("_process" in methods)}, {int("_physics_process" in methods)}, {factory}}},')
    counts = " + ".join(f"$instances_{i}.length" for i in range(len(scripts)))
    lines += ["    end", "    0", "  end", "  def self.instance_count", "    " + (counts or "0"), "  end", "end"]
    update("build/entry.rb", "\n".join(lines) + "\n")
    update("build/scripts.inc", "\n".join(table + ["};", ""]))

if __name__ == "__main__":
    if sys.argv[1:] == ["--coverage"]:
        import json
        from api_coverage import coverage
        summary, report = coverage(json.loads(Path("build/extension_api.json").read_text()))
        update("build/coverage.txt", report)
        print(summary, "Full report in build/coverage.txt", sep="\n")
    else:
        generate()
