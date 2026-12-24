"""Generate Spinel dispatch and matching Godot callback metadata."""
from dataclasses import dataclass
from hashlib import sha256
import json
from pathlib import Path
import re
import sys
from selection import profile
from bindings import BASES, RESERVED, generate_bindings
from exports import DECLARATION, parse_exports

class ScriptGenerator:
    def __init__(self, exporting=False):
        self.exporting = exporting
        self.scripts = []

    def main(self):
        self.reserved = binding_metadata()
        self.collect_scripts()
        self.write_entry()
        self.write_metadata()
        self.write_export_rules()

    def collect_scripts(self):
        sources = sha256()
        for file in ruby_files():
            path = file.relative_to("demo")
            if self.exporting and str(path) in DEMO_TESTS:
                continue
            source = file.read_text()
            # Include helpers and paths so edits, deletions and renames invalidate the build.
            sources.update(str(path).encode() + b"\0" + source.encode() + b"\0")
            script = self.parse_script(file, source)
            if script:
                self.scripts.append(script)
        update("build/ruby-sources.sha256", sources.hexdigest() + "\n")

    def parse_script(self, file, source):
        path = file.relative_to("demo")
        classes = re.findall(r"^[ \t]*class[ \t]+([A-Z]\w*)[ \t]*<[ \t]*Godot::(\w+)\b", source, re.M)
        if not classes:
            return None
        if not re.fullmatch(r"[a-zA-Z0-9_ /-]+\.rb", str(path)):
            sys.exit(f"{file}: unsupported script path")
        if len(classes) != 1 or classes[0][1] not in BASES:
            sys.exit(f"{file}: expected one Godot subclass from {BASES}")
        name, base = classes[0]
        if any(name == script.name for script in self.scripts):
            sys.exit(f"{file}: duplicate class {name}")
        methods = set(re.findall(r"^\s*def\s+(_\w+)\b", source, re.M))
        try:
            exports = parse_exports(source, file, RESERVED.union(self.reserved[base]))
        except ValueError as error:
            sys.exit(str(error))
        if exports and base == "SceneTree":
            sys.exit(f"{file}: exports require an attached node")
        return Script(path, name, base, methods, exports)

    def write_entry(self):
        lines = ['require_relative "./bindings"', 'require_relative "../src/game"']
        for script in self.scripts:
            lines.append(f'require_relative "../demo/{script.path.with_suffix("")}"')
        lines.extend(self.accessors())
        lines.extend(self.dispatch())
        update("build/entry.rb", "\n".join(lines) + "\n")

    def accessors(self):
        lines = []
        for index, script in enumerate(self.scripts):
            if script.exports:
                lines.append(f"class {script.name}")
                for slot, prop in enumerate(script.exports):
                    lines.extend(prop.accessors(index, slot))
                lines.append("end")
        return lines

    def dispatch(self):
        # Spinel marks global hashes as GC roots. Each attachment owns one entry.
        indices = range(len(self.scripts))
        lines = [f"$instances_{i} = {{}}" for i in indices]
        lines += [
            "$node_scripts = {}",
            "module Game",
            "  #: (Integer, Integer, Integer, Float, Integer, Integer) -> Integer",
            "  def self.dispatch(index, id, event, delta, token, argument)",
            "    case index",
        ]
        if not self.scripts:
            lines.append("    when -1 then nil")
        for index, script in enumerate(self.scripts):
            lines.extend(script.dispatch(index))
        counts = " + ".join(f"$instances_{i}.length" for i in indices)
        lines += ["    end", "    0", "  end", "  def self.instance_count", "    " + (counts or "0"), "  end", "end"]
        return lines

    def write_metadata(self):
        table = ["static const ScriptInfo scripts[] = {"]
        table.extend(script.metadata() for script in self.scripts)
        table += ["};", f"const unsigned script_count = {len(self.scripts)};", ""]
        update("build/scripts.inc", "\n".join(table))

    def write_export_rules(self):
        # Keep editor validation in sync with inherited Godot names and Ruby helpers.
        rules = [f"static const char *export_pattern = {json.dumps(DECLARATION)};",
                 "static const struct { const char *base, *names; } export_reserved[] = {"]
        for base in BASES:
            names = " ".join(sorted(RESERVED.union(self.reserved[base])))
            rules.append(f'    {{"{base}", {json.dumps(" " + names + " ")} }},')
        update("build/export_rules.inc", "\n".join(rules + ["};", ""]))

def update(path, text):
    file = Path(path)
    if not file.exists() or file.read_text() != text:
        file.write_text(text)

def binding_metadata():
    # Binding discovery depends on the engine API and generator, not gameplay.
    cache = Path("build/binding-names.json")
    outputs = [cache, Path("build/profile.json"), Path("build/bindings.rbs"), Path("build/spinel.rbs"),
               Path("build/bindings.inc"), Path("build/bindings.rb"), Path("build/bindings-skipped.txt")]
    inputs = [Path("src/selection.py"), Path("src/candidates.py"), Path("build/extension_api.json"),
              Path("src/bindings.py"), Path("src/binding_rbs.py"), Path(__file__),
              Path(".rufo"), Path(".clang-format"), Path("mise.toml")]
    if all(p.exists() for p in outputs) and cache.stat().st_mtime_ns > max(p.stat().st_mtime_ns for p in inputs):
        data = json.loads(cache.read_text())
        if data.get("profile") == profile():
            return data["reserved"]
    # A failed profile switch must never leave an old cache key over mixed outputs.
    cache.unlink(missing_ok=True)
    reserved = {name: sorted(names) for name, names in generate_bindings(update).items()}
    cache.write_text(json.dumps(dict(profile=profile(), reserved=reserved), sort_keys=True))
    return reserved


def ruby_files():
    for file in sorted(Path("demo").rglob("*.rb")):
        path = file.relative_to("demo")
        if path.parts[0] != "addons" and not any(p.startswith(".") for p in path.parts):
            yield file


# Mirror the demo test exclusions in export_presets.cfg. Do not drop gameplay
# just because a new script happens to have a similar name.
DEMO_TESTS = {"check.rb", "check_bindings.rb", "check_exports.rb", "check_motion.rb",
              "check_stream.rb", "check_mouse.rb", "resource_probe.rb"}

@dataclass
class Script:
    path: Path
    name: str
    base: str
    methods: set
    exports: list

    @property
    def start(self):
        return "_initialize" if self.base == "SceneTree" else "_ready"

    def dispatch(self, index):
        lines = []
        name = self.name
        methods = self.methods
        start = self.start
        slot = f"$instances_{index}[id]"
        bind = ".__bind(Godot.gs_current_id)" if self.base != "SceneTree" else ""
        lines += [f"    when {index}", "      case event", f"      when 0 then {slot} = {name}.new{bind}"]
        if bind:
            lines.append(f"        $node_scripts[Godot.gs_current_id] = {slot}")
        lines.append(f"      when 1 then $instances_{index}.delete(id)")
        if bind:
            lines.append("        $node_scripts.delete(Godot.gs_current_id)")
            lines.append(f"      when 5 then {slot}.__emit(token, argument)")
            lines.append(f"      when 6 then {slot}.__disconnect(token)")
        if start in methods:
            lines.append(f"      when 2 then {slot}.{start}")
        if "_process" in methods:
            lines.append(f"      when 3 then {slot}._process(delta)")
        if "_physics_process" in methods:
            lines.append(f"      when 4 then {slot}._physics_process(delta)")
        lines.append("      end")
        return lines

    def metadata(self):
        declarations = json.dumps("\n".join(prop.declaration for prop in self.exports), ensure_ascii=False)
        callbacks = [self.start, "_process", "_physics_process"]
        flags = ", ".join(str(int(name in self.methods)) for name in callbacks)
        return f'    {{"res://{self.path}", "{self.base}", "{self.start}", {flags}, {declarations}}},'

if __name__ == "__main__":
    if sys.argv[1:] == ["--profile"]:
        binding_metadata()
    elif sys.argv[1:] == ["--coverage"]:
        from api_coverage import coverage
        summary, report = coverage(json.loads(Path("build/extension_api.json").read_text()))
        update("build/coverage.txt", report)
        print(summary, "Full report in build/coverage.txt", sep="\n")
    else:
        ScriptGenerator().main()
