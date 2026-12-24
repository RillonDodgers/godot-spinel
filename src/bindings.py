"""Generate the supported subset of Godot's extension API for Spinel."""
import json
from pathlib import Path

BASES = ("Control", "Node2D", "SceneTree")
METHODS = {"Node2D": ["translate", "rotate", "to_local", "to_global"]}
PROPERTIES = {"Node2D": ["position", "global_position", "rotation", "scale"]}


def index(items):
    return {item["name"]: item for item in items}


def emit_method(owner, method, fields, ffi, cpp):
    name = method["name"]
    symbol = f"gs_{owner.lower()}_{name}"
    args = method.get("arguments", [])
    result = method.get("return_value", {}).get("type", "void")
    if (any(method[k] for k in ("is_static", "is_virtual", "is_vararg"))
            or any(a["type"] not in ("Vector2", "float") or "default_value" in a for a in args)
            or result not in ("Vector2", "float", "void")):
        raise ValueError(f"Unsupported signature for {owner}.{name}: {method}")

    params = ["uint64_t id"]
    types = [":uint64"]
    values = ["@native_id || Godot.gs_current_id"]
    native = []
    for arg in args:
        key = arg["name"]
        if arg["type"] == "Vector2":
            parts = [f"{key}_{field}" for field in fields]
            values.extend(f"{key}.{field}" for field in fields)
            native.append(f'Vector2({", ".join(parts)})')
        else:
            parts = [key]
            values.append(key)
            native.append(key)
        params.extend(f"double {p}" for p in parts)
        types.extend([":double"] * len(parts))

    if result == "Vector2":
        params.append("void *out")
        values.append("Godot.vector_out")
        types.append(":ptr")
    ret = "double" if result == "float" else "void"
    ffi.append(f'  ffi_func :{symbol}, [{", ".join(types)}], :{ret}')
    ruby = [f'    def {name}({", ".join(a["name"] for a in args)})',
            f'      Godot.{symbol}({", ".join(values)})']
    cpp.extend([f'extern "C" {ret} {symbol}({", ".join(params)}) {{',
                f'    auto *self = Object::cast_to<{owner}>(ObjectDB::get_instance(id));'])
    call = f'self->{name}({", ".join(native)})'
    if result == "Vector2":
        # Copy via an unaligned FFI buffer. Consume immediately on the main thread.
        cpp.extend([f"    Vector2 value = self ? {call} : Vector2();",
                    '    double parts[] = {' + ", ".join(f"value.{f}" for f in fields) + '};',
                    "    std::memcpy(out, parts, sizeof(parts));",
                    "    ERR_FAIL_NULL(self);"])
        parts = ", ".join(f"Godot.read_{f}(Godot.vector_out)" for f in fields)
        ruby.append(f"      Godot::Vector2.new({parts})")
    elif result == "float":
        cpp.extend(["    ERR_FAIL_NULL_V(self, 0.0);", f"    return {call};"])
    else:
        cpp.extend(["    ERR_FAIL_NULL(self);", f"    {call};"])
    cpp.append("}")
    return ruby + ["    end"]


def generate_bindings(update):
    api = json.loads(Path("build/extension_api.json").read_text())
    classes = index(api["classes"])
    vector = index(api["builtin_classes"])["Vector2"]
    fields = [m["name"] for m in vector["members"]]
    if (fields != ["x", "y"] or any(m["type"] != "float" for m in vector["members"])
            or not any(c.get("arguments") == vector["members"] for c in vector["constructors"])):
        raise ValueError("Unsupported Vector2 layout or constructor")
    ffi = ["module Godot", "  ffi_func :gs_current_id, [], :uint64",
           f"  ffi_buffer :vector_out, {8 * len(fields)}"]
    ffi.extend(f"  ffi_read_f64 :read_{f}, {8*i}" for i, f in enumerate(fields))
    ruby = ["  class Vector2", f'    def initialize({", ".join(fields)})']
    ruby.extend(f"      @{f} = {f}.to_f" for f in fields)
    ruby.append("    end")
    for f in fields:
        ruby.extend([f"    def {f}", f"      @{f}", "    end",
                     f"    def {f}=(value)", f"      @{f} = value.to_f", "    end"])
    ruby.append("  end")
    cpp = []
    emitted = set()

    def emit(owner):
        if owner in emitted:
            return
        cls = classes[owner]
        parent = cls.get("inherits")
        if parent:
            emit(parent)
        emitted.add(owner)
        ruby.append(f"  class {owner}" + (f" < {parent}" if parent else ""))
        if owner == "Node2D":
            ruby.extend(["    def __bind(id)", "      @native_id = id", "      self", "    end"])
        methods = index(cls.get("methods", []))
        properties = index(cls.get("properties", []))
        selected = list(METHODS.get(owner, []))
        for key in PROPERTIES.get(owner, []):
            prop = properties[key]
            getter, setter = prop["getter"], prop["setter"]
            if ("index" in prop or methods[getter].get("arguments")
                    or methods[getter]["return_value"]["type"] != prop["type"]
                    or [a["type"] for a in methods[setter]["arguments"]] != [prop["type"]]):
                raise ValueError(f"Unsupported property {owner}.{key}")
            selected.extend([getter, setter])
            ruby.extend([f"    def {key}", f"      {getter}()", "    end",
                         f"    def {key}=(value)", f"      {setter}(value)", "    end"])
        for key in dict.fromkeys(selected):
            ruby.extend(emit_method(owner, methods[key], fields, ffi, cpp))
        ruby.append("  end")

    for base in BASES:
        emit(base)
    update("build/bindings.rb", "\n".join(ffi + ruby + ["end", ""]))
    update("build/bindings.inc", "\n".join(cpp) + "\n")
