"""Generate the supported subset of Godot's extension API for Spinel."""
from dataclasses import dataclass
import json
from pathlib import Path
import re

BASES = ("Control", "Node2D", "SceneTree")
TARGETS = ("Node2D",)

# Ruby keywords, core object operations and handwritten helpers in game.rb.
RESERVED = set("""
alias and begin break case class def defined do else elsif end ensure false for if
in module next nil not or redo rescue retry return self super then true undef
unless until when while yield initialize clone dup inspect send method methods
object_id hash freeze display extend public_send raise puts print require to_s
text script_path class_name set_process set_script get_node_2d get_node add_scene quit
""".split())


@dataclass(frozen=True)
class Conversion:
    # Scalars cross directly. Composite values cross as double components
    # and return through a shared buffer, copied immediately on the main thread.
    native: str
    abi: str
    fallback: str
    fields: tuple = ()
    buffer: str = ""


TYPES = {
    "float": Conversion("double", "double", "0.0"),
    "Vector2": Conversion("Vector2", "double", "Vector2()", ("x", "y"), "vector_out"),
}


@dataclass(frozen=True)
class Signature:
    arguments: tuple
    result: str


def index(items):
    return {item["name"]: item for item in items}


def name_error(name):
    if not re.fullmatch(r"[a-z][a-z0-9_]*", name):
        return "non-public or invalid name"
    if name in RESERVED:
        return "reserved Ruby or helper name"


def method_error(method, signature):
    for flag in ("is_static", "is_virtual", "is_vararg"):
        if method.get(flag):
            return flag[3:]
    for arg in method.get("arguments", []):
        if "default_value" in arg:
            return f"default argument {arg['name']}"
        if arg["type"] not in TYPES:
            return f"unsupported argument {arg['name']} ({arg['type']})"
    if signature.result != "void" and signature.result not in TYPES:
        return f"unsupported return {signature.result}"


def property_error(prop, methods):
    kind = prop["type"]
    if "index" in prop:
        return "indexed property"
    if kind not in TYPES:
        return f"unsupported type {kind}"
    getter = prop.get("getter")
    if methods.get(getter) != Signature((), kind):
        return f"missing or incompatible getter {getter}"
    setter = prop.get("setter")
    if setter and methods.get(setter) != Signature((kind,), "void"):
        return f"missing or incompatible setter {setter}"
    if prop["name"] in methods and prop["name"] != getter:
        return "name conflicts with method"


def discover(cls):
    methods, properties, skipped = {}, {}, []
    for method in sorted(cls.get("methods", []), key=lambda m: m["name"]):
        name = method["name"]
        signature = Signature(tuple(a["type"] for a in method.get("arguments", [])),
                              method.get("return_value", {"type": "void"})["type"])
        reason = name_error(name) or method_error(method, signature)
        if name in methods:
            reason = "duplicate method"
        if reason:
            skipped.append(f"{cls['name']}.{name} (method): {reason}")
        else:
            methods[name] = signature

    for prop in sorted(cls.get("properties", []), key=lambda p: p["name"]):
        name = prop["name"]
        reason = name_error(name) or property_error(prop, methods)
        if name in properties:
            reason = "duplicate property"
        if reason:
            skipped.append(f"{cls['name']}.{name} (property): {reason}")
        else:
            properties[name] = (prop["getter"], prop.get("setter"))
    return methods, properties, skipped


def emit_method(owner, name, signature, ffi, cpp):
    symbol = f"gs_{owner.lower()}_{name}"
    params = ["uint64_t id"]
    types = [":uint64"]
    values = ["@native_id || Godot.gs_current_id"]
    native = []
    # Positional names avoid Godot arguments shadowing ABI parameters or keywords.
    args = [f"arg{i}" for i in range(len(signature.arguments))]
    for key, kind in zip(args, signature.arguments):
        conv = TYPES[kind]
        parts = [f"{key}_{f}" for f in conv.fields] or [key]
        values.extend([f"{key}.{f}" for f in conv.fields] or [key])
        native.append(f'{conv.native}({", ".join(parts)})' if conv.fields else key)
        params.extend(f"{conv.abi} {p}" for p in parts)
        types.extend([f":{conv.abi}"] * len(parts))

    result = None if signature.result == "void" else TYPES[signature.result]
    if result and result.fields:
        params.append("void *out")
        values.append(f"Godot.{result.buffer}")
        types.append(":ptr")
    ret = result.abi if result and not result.fields else "void"
    ffi.append(f'  ffi_func :{symbol}, [{", ".join(types)}], :{ret}')
    ruby = [f'    def {name}({", ".join(args)})',
            f'      Godot.{symbol}({", ".join(values)})']
    cpp.extend([f'extern "C" {ret} {symbol}({", ".join(params)}) {{',
                f'    auto *self = Object::cast_to<{owner}>(ObjectDB::get_instance(id));'])
    call = f'self->{name}({", ".join(native)})'
    if result and result.fields:
        fields = ", ".join(f"value.{f}" for f in result.fields)
        cpp.extend([f"    {result.native} value = self ? {call} : {result.fallback};",
                    f"    {result.abi} parts[] = {{{fields}}};",
                    "    std::memcpy(out, parts, sizeof(parts));",
                    "    ERR_FAIL_NULL(self);"])
        parts = ", ".join(f"Godot.read_{result.buffer}_{f}(Godot.{result.buffer})" for f in result.fields)
        ruby.append(f"      Godot::{result.native}.new({parts})")
    elif result:
        cpp.extend([f"    ERR_FAIL_NULL_V(self, {result.fallback});", f"    return {call};"])
    else:
        cpp.extend(["    ERR_FAIL_NULL(self);", f"    {call};"])
    cpp.append("}")
    return ruby + ["    end"]


def emit_value_type(conv, builtin, ffi, ruby):
    members = builtin["members"]
    fields = conv.fields
    if (tuple(m["name"] for m in members) != fields or any(m["type"] != "float" for m in members)
            or not any(c.get("arguments") == members for c in builtin["constructors"])):
        raise ValueError(f"Unsupported {conv.native} layout or constructor")
    ffi.append(f"  ffi_buffer :{conv.buffer}, {8 * len(fields)}")
    ffi.extend(f"  ffi_read_f64 :read_{conv.buffer}_{f}, {8*i}" for i, f in enumerate(fields))
    ruby.extend([f"  class {conv.native}", f'    def initialize({", ".join(fields)})'])
    ruby.extend(f"      @{f} = {f}.to_f" for f in fields)
    ruby.append("    end")
    for f in fields:
        ruby.extend([f"    def {f}", f"      @{f}", "    end",
                     f"    def {f}=(value)", f"      @{f} = value.to_f", "    end"])
    ruby.append("  end")


def generate_bindings(update):
    generate(json.loads(Path("build/extension_api.json").read_text()), update)


def generate(api, update):
    classes = index(api["classes"])
    builtins = index(api["builtin_classes"])
    ffi = ["module Godot", "  ffi_func :gs_current_id, [], :uint64"]
    ruby = []
    for name, conv in TYPES.items():
        if conv.fields:
            emit_value_type(conv, builtins[name], ffi, ruby)
    cpp = []
    emitted = set()
    report = []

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
        if owner in TARGETS:
            methods, properties, skipped = discover(cls)
            report.extend(skipped)
            for name, signature in methods.items():
                ruby.extend(emit_method(owner, name, signature, ffi, cpp))
            for key, (getter, setter) in properties.items():
                if key != getter:
                    ruby.extend([f"    def {key}", f"      {getter}()", "    end"])
                if setter:
                    ruby.extend([f"    def {key}=(value)", f"      {setter}(value)", "    end"])
        ruby.append("  end")

    for base in BASES + TARGETS:
        emit(base)
    update("build/bindings-skipped.txt", "".join(line + "\n" for line in report))
    update("build/bindings.rb", "\n".join(ffi + ruby + ["end", ""]))
    update("build/bindings.inc", "\n".join(cpp) + "\n")
