"""Parse literal Ruby export declarations and emit typed property accessors."""
from dataclasses import dataclass
import math
import re


# Shared with the editor's ECMAScript regex. Keep capture groups stable.
DECLARATION = r'''\s*export\s+:([a-z][a-z0-9_]*)\s*,\s*default:\s*(true|false|-?(?:0|[1-9][0-9]*)(?:\.[0-9]+(?:[eE][+-]?[0-9]+)?)?|"[^"\\]*"|'[^'\\]*')\s*(?:#.*)?'''


@dataclass(frozen=True)
class Export:
    name: str
    kind: str
    default: str

    @property
    def declaration(self):
        return f"export :{self.name}, default: {self.default}"

    def accessors(self, script, slot):
        args = f"@native_id || Godot.gs_current_id, {script}, {slot}"
        comparison = " != 0" if self.kind == "bool" else ""
        value = "(value ? 1 : 0)" if self.kind == "bool" else "value"
        return [f"  def {self.name}",
                f"    Godot.gs_export_{self.kind}({args}){comparison}", "  end",
                f"  def {self.name}=(value)",
                f"    Godot.gs_set_export_{self.kind}({args}, {value})", "  end"]


def literal_kind(value):
    # DECLARATION has already checked the spelling of the literal.
    if value in ("true", "false"):
        return "bool"
    if value[0] in ("'", '"'):
        if "#{" not in value:
            return "string"
    elif "." in value:
        if math.isfinite(float(value)):
            return "float"
    elif -(2**63) <= int(value) < 2**63:
        return "int"
    raise ValueError("expected a literal float, integer, boolean or plain quoted string")


def parse_exports(source, path, reserved):
    used = set(reserved)
    used.update(re.findall(r"^\s*def\s+([a-z_]\w*)", source, re.M))
    result = []
    for number, line in enumerate(source.splitlines(), 1):
        if not re.match(r"^\s*export\b", line):
            continue
        match = re.fullmatch(DECLARATION, line)
        location = f"{path}:{number}"
        if not match:
            raise ValueError(f"{location}: expected export :name, default: literal")
        name, value = match.groups()
        if name in used:
            raise ValueError(f"{location}: duplicate or reserved export '{name}'")
        try:
            result.append(Export(name, literal_kind(value), value))
        except ValueError as error:
            raise ValueError(f"{location}: {error}") from error
        used.add(name)
    return result
