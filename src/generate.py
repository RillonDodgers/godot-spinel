"""Generate Spinel dispatch and matching Godot callback metadata."""
from hashlib import sha256
import json
from pathlib import Path
import re
import sys
from bindings import BASES, RESERVED, generate_bindings
from exports import DECLARATION, parse_exports


def update(path, text):
    file = Path(path)
    if not file.exists() or file.read_text() != text:
        file.write_text(text)

def binding_metadata():
    # Binding discovery depends on the engine API and generator, not gameplay.
    cache = Path("build/binding-names.json")
    outputs = [cache, Path("build/bindings.inc"), Path("build/bindings.rb"), Path("build/bindings-skipped.txt")]
    inputs = [Path("build/extension_api.json"), Path("src/bindings.py"), Path(__file__)]
    if all(p.exists() for p in outputs) and cache.stat().st_mtime_ns > max(p.stat().st_mtime_ns for p in inputs):
        return json.loads(cache.read_text())
    reserved = {name: sorted(names) for name, names in generate_bindings(update).items()}
    cache.write_text(json.dumps(reserved, sort_keys=True))
    return reserved


def ruby_files():
    for file in sorted(Path("demo").rglob("*.rb")):
        path = file.relative_to("demo")
        if path.parts[0] != "addons" and not any(p.startswith(".") for p in path.parts):
            yield file


# Mirror the demo test exclusions in export_presets.cfg. Do not drop gameplay
# just because a new script happens to have a similar name.
DEMO_TESTS = {"check.rb", "check_bindings.rb", "check_exports.rb", "check_motion.rb", "check_stream.rb"}


def generate(exporting=False):
    reserved = binding_metadata()
    scripts = []
    sources = sha256()
    for file in ruby_files():
        path = file.relative_to("demo")
        if exporting and str(path) in DEMO_TESTS:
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
            exports = parse_exports(source, file, RESERVED.union(reserved[base]))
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
        declarations = json.dumps("\n".join(prop.declaration for prop in exports), ensure_ascii=False)
        table.append(f'    {{"res://{path}", "{base}", "{start}", {int(start in methods)}, '
                     f'{int("_process" in methods)}, {int("_physics_process" in methods)}, {declarations}}},')
    counts = " + ".join(f"$instances_{i}.length" for i in range(len(scripts)))
    lines += ["    end", "    0", "  end", "  def self.instance_count", "    " + (counts or "0"), "  end", "end"]
    update("build/entry.rb", "\n".join(lines) + "\n")
    update("build/scripts.inc", "\n".join(table + ["};", f"const unsigned script_count = {len(scripts)};", ""]))
    # Keep editor validation in sync with inherited Godot names and Ruby helpers.
    rules = [f"static const char *export_pattern = {json.dumps(DECLARATION)};",
             "static const struct { const char *base, *names; } export_reserved[] = {"]
    for base in BASES:
        names = " ".join(sorted(RESERVED.union(reserved[base])))
        rules.append(f'    {{"{base}", {json.dumps(" " + names + " ")} }},')
    update("build/export_rules.inc", "\n".join(rules + ["};", ""]))

if __name__ == "__main__":
    if sys.argv[1:] == ["--coverage"]:
        from api_coverage import coverage
        summary, report = coverage(json.loads(Path("build/extension_api.json").read_text()))
        update("build/coverage.txt", report)
        print(summary, "Full report in build/coverage.txt", sep="\n")
    else:
        generate()
