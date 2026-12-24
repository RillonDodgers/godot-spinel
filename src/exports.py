"""Parse literal Ruby export declarations and emit typed property accessors."""
from dataclasses import dataclass
import json
import math
import re


@dataclass(frozen=True)
class Export:
    name: str
    kind: str
    default: str

    def cpp(self):
        value = self.default
        if self.kind == "int":
            value = "INT64_MIN" if value == str(-(2**63)) else f"int64_t({value})"
        elif self.kind == "string":
            value = f"String::utf8({value})"
        return f'{{"{self.name}", {value}}}'

    def accessors(self, script, slot):
        args = f"@native_id || Godot.gs_current_id, {script}, {slot}"
        comparison = " != 0" if self.kind == "bool" else ""
        value = "(value ? 1 : 0)" if self.kind == "bool" else "value"
        return [f"  def {self.name}",
                f"    Godot.gs_export_{self.kind}({args}){comparison}", "  end",
                f"  def {self.name}=(value)",
                f"    Godot.gs_set_export_{self.kind}({args}, {value})", "  end"]


def literal(value):
    if value in ("true", "false"):
        return "bool", value
    if re.fullmatch(r"-?(0|[1-9][0-9]*)", value) and -(2**63) <= int(value) < 2**63:
        return "int", str(int(value))
    if re.fullmatch(r"-?(0|[1-9][0-9]*)\.[0-9]+([eE][+-]?[0-9]+)?", value) and math.isfinite(float(value)):
        return "float", repr(float(value))
    if re.fullmatch(r'''("[^"\\]*"|'[^'\\]*')''', value) and "#{" not in value:
        return "string", json.dumps(value[1:-1], ensure_ascii=False)
    raise ValueError("expected a literal float, integer, boolean or plain quoted string")


def parse_exports(source, path, reserved):
    used = set(reserved)
    used.update(re.findall(r"^\s*def\s+([a-z_]\w*)", source, re.M))
    result = []
    for number, line in enumerate(source.splitlines(), 1):
        if not re.match(r"^\s*export\b", line):
            continue
        match = re.fullmatch(r'''\s*export\s+:([a-z][a-z0-9_]*)\s*,\s*default:\s*("[^"]*"|'[^']*'|[^#\s]+)\s*(?:#.*)?''', line)
        location = f"{path}:{number}"
        if not match:
            raise ValueError(f"{location}: expected export :name, default: literal")
        name, value = match.groups()
        if name in used:
            raise ValueError(f"{location}: duplicate or reserved export '{name}'")
        try:
            result.append(Export(name, *literal(value)))
        except ValueError as error:
            raise ValueError(f"{location}: {error}") from error
        used.add(name)
    return result
