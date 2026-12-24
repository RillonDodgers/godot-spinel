"""Generate the supported subset of Godot's extension API for Spinel."""
from dataclasses import dataclass
import json
from pathlib import Path
import re
import subprocess

BASES = ("Control", "Node2D", "CharacterBody2D", "Area2D", "SceneTree")
TARGETS = ("CanvasItem", "Node2D", "CollisionObject2D", "PhysicsBody2D",
           "CharacterBody2D", "Area2D", "Input", "Engine")

# Ruby keywords, core object operations and handwritten helpers in game.rb.
RESERVED = set("""
alias and begin break case class def defined do else elsif end ensure false for if
in module next nil not or redo rescue retry return self super then true undef
unless until when while yield initialize clone dup inspect send method methods
object_id hash freeze display extend public_send raise puts print require to_s
text script_path class_name set_process set_script get_node_2d get_node add_scene quit queue_free spawn_scene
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
    ffi: str = ""
    component: str = "float"

    def ruby_arg(self, name):
        return f"({name} ? 1 : 0)" if self.native == "bool" else name

    def cpp_arg(self, name):
        if self.ffi == "str":
            return f"{self.native}(String::utf8({name}))"
        return name


TYPES = {
    "bool": Conversion("bool", "int", "0"),
    "int": Conversion("int64_t", "int64_t", "0", ffi="int64"),
    "String": Conversion("String", "const char *", '""', ffi="str"),
    "StringName": Conversion("StringName", "const char *", '""', ffi="str"),
    "Vector2i": Conversion("Vector2i", "double", "Vector2i()", ("x", "y"), "v2i_out", component="int"),
    "Vector3": Conversion("Vector3", "double", "Vector3()", ("x", "y", "z"), "v3_out"),
    "Color": Conversion("Color", "double", "Color()", ("r", "g", "b", "a"), "color_out"),
    "float": Conversion("double", "double", "0.0"),
    "Vector2": Conversion("Vector2", "double", "Vector2()", ("x", "y"), "vector_out"),
}


@dataclass(frozen=True)
class Signature:
    arguments: tuple
    result: str
    defaults: tuple = ()


@dataclass
class ClassBinding:
    parent: str
    singleton: bool
    methods: list
    properties: dict
    signals: dict


def format_source(lines, *command):
    return subprocess.run(
        ["mise", "exec", "--", *command],
        input="\n".join(lines), text=True, stdout=subprocess.PIPE, check=True,
    ).stdout


class BindingGenerator:
    def __init__(self, api):
        self.api = api
        self.bindings = {}
        self.report = []

    def main(self, update):
        self.load_api()
        self.discover_bindings()
        self.generate_ruby()
        self.generate_cpp()
        self.format_sources()
        self.write_files(update)

    def load_api(self):
        self.classes = index(self.api["classes"])
        self.builtins = index(self.api["builtin_classes"])
        self.singletons = {entry["type"] for entry in self.api.get("singletons", [])}

    def discover_bindings(self):
        for owner in BASES + TARGETS:
            self.discover_class(owner)

    def discover_class(self, owner):
        if owner in self.bindings:
            return
        cls = self.classes[owner]
        parent = cls.get("inherits")
        if parent:
            self.discover_class(parent)
        singleton = owner in self.singletons
        methods, properties, signals = {}, {}, {}
        if owner in TARGETS:
            methods, properties, skipped = discover(cls)
            self.report.extend(skipped)
            if not singleton:
                signals, skipped = discover_signals(cls, methods, properties)
                self.report.extend(skipped)
        wrappers = [MethodBinding(owner, name, sig, singleton) for name, sig in methods.items()]
        self.bindings[owner] = ClassBinding(parent, singleton, wrappers, properties, signals)

    def generate_ruby(self):
        self.ffi = ["module Godot", "ffi_func :gs_current_id, [], :uint64"]
        self.ruby = []
        for name, conversion in TYPES.items():
            if conversion.fields:
                emit_value_type(conversion, self.builtins[name], self.ffi, self.ruby)
        for owner, binding in self.bindings.items():
            self.emit_class(owner, binding)
        self.ruby.append("end")

    def emit_class(self, owner, binding):
        parent = binding.parent
        self.ruby.append(f"class {owner}" + (f" < {parent}" if parent else ""))
        if owner == "CanvasItem":
            self.ruby.extend([
                "def __bind(id)",
                "@native_id = id",
                '@path = "."',
                "@connections = []",
                "self",
                "end",
            ])
        for name, arity in binding.signals.items():
            self.ruby.extend([
                f"def {name}",
                f'@__signal_{name} ||= Godot::BlockSignal.new(@native_id, "{name}", {arity}, @connections)',
                "end",
            ])
        for method in binding.methods:
            method.emit_ffi(self.ffi)
            self.ruby.extend(method.ruby_method())
        self.emit_properties(binding.properties, binding.singleton)
        self.ruby.append("end")

    def emit_properties(self, properties, singleton):
        prefix = "self." if singleton else ""
        for key, (getter, setter) in properties.items():
            if key != getter:
                self.ruby.extend([f"def {prefix}{key}", f"{getter}()", "end"])
            if setter:
                self.ruby.extend([f"def {prefix}{key}=(value)", f"{setter}(value)", "end"])

    def generate_cpp(self):
        self.cpp = []
        for owner, binding in self.bindings.items():
            if owner in TARGETS:
                self.include_header(owner)
                for method in binding.methods:
                    method.emit_cpp(self.cpp)

    def include_header(self, owner):
        header = re.sub(r"(.)([A-Z][a-z]+)", r"\1_\2", owner)
        header = re.sub(r"([a-z0-9])([A-Z])", r"\1_\2", header)
        header = header.replace("2_D", "2D").replace("3_D", "3D").lower()
        self.cpp.append(f"#include <godot_cpp/classes/{header}.hpp>")

    def format_sources(self):
        self.ruby_source = format_source(self.ffi + self.ruby, "rufo", "--simple-exit")
        self.cpp_source = format_source(self.cpp, "clang-format", "--style=file:.clang-format",
                                        "--assume-filename=bindings.cpp", "--fail-on-incomplete-format")

    def write_files(self, update):
        update("build/bindings-skipped.txt", "".join(line + "\n" for line in self.report))
        update("build/bindings.rb", self.ruby_source)
        update("build/bindings.inc", self.cpp_source)

    def reserved_names(self):
        reserved = {}
        for base in BASES:
            names = {"export"}
            owner = base
            while owner:
                cls = self.classes[owner]
                for key in ("methods", "properties", "signals"):
                    names.update(member["name"] for member in cls.get(key, []))
                owner = cls.get("inherits")
            reserved[base] = names
        return reserved

def literal_default(kind, value):
    if kind == "bool":
        return value in ("true", "false")
    if kind == "int":
        return bool(re.fullmatch(r"-?(0|[1-9][0-9]*)", value))
    return kind == "float" and bool(re.fullmatch(r"-?[0-9]+(?:[.][0-9]+)?(?:[eE][+-]?[0-9]+)?", value))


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
    optional = False
    for arg in method.get("arguments", []):
        if "default_value" in arg:
            optional = True
            if not literal_default(arg["type"], arg["default_value"]):
                return f"default argument {arg['name']}"
        elif optional:
            return "required argument after default"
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
        args = method.get("arguments", [])
        signature = Signature(tuple(a["type"] for a in args),
                              method.get("return_value", {"type": "void"})["type"],
                              tuple(a["default_value"] for a in args if "default_value" in a))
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


def discover_signals(cls, methods, properties):
    signals, skipped = {}, []
    for signal in sorted(cls.get("signals", []), key=lambda item: item["name"]):
        name = signal["name"]
        args = tuple(arg["type"] for arg in signal.get("arguments", []))
        reason = name_error(name)
        if name in methods or name in properties or name in signals:
            reason = "name conflicts with another member"
        elif args not in ((), ("Node2D",), ("Area2D",)):
            reason = "unsupported signal arguments " + ", ".join(args)
        if reason:
            skipped.append(f"{cls['name']}.{name} (signal): {reason}")
        else:
            signals[name] = len(args)
    return signals, skipped

class MethodBinding:
    def __init__(self, owner, name, signature, singleton):
        self.owner = owner
        self.name = name
        self.signature = signature
        self.singleton = singleton
        self.symbol = f"gs_{owner.lower()}_{name}"
        self.result = None if signature.result == "void" else TYPES[signature.result]
        self.params = []
        self.types = []
        self.values = []
        self.native = []
        # Positional names avoid shadowing ABI parameters or keywords.
        self.args = [f"arg{i}" for i in range(len(signature.arguments))]
        self.prepare_receiver()
        self.prepare_arguments()
        self.prepare_result()

    def prepare_receiver(self):
        if self.singleton:
            self.receiver = f"{self.owner}::get_singleton()"
        else:
            self.receiver = f"Object::cast_to<{self.owner}>(ObjectDB::get_instance(id))"
            self.params.append("uint64_t id")
            self.types.append(":uint64")
            self.values.append("@native_id || Godot.gs_current_id")

    def prepare_arguments(self):
        for key, kind in zip(self.args, self.signature.arguments):
            conv = TYPES[kind]
            parts = [f"{key}_{f}" for f in conv.fields] or [key]
            self.values.extend([f"{key}.{f}" for f in conv.fields] or [conv.ruby_arg(key)])
            self.native.append(f'{conv.native}({", ".join(parts)})' if conv.fields else conv.cpp_arg(key))
            self.params.extend(f"{conv.abi} {p}" for p in parts)
            self.types.extend([f":{conv.ffi or conv.abi}"] * len(parts))
        defaults = self.signature.defaults
        for i, default in enumerate(defaults, len(self.args) - len(defaults)):
            self.args[i] += f" = {default}"

    def prepare_result(self):
        if self.result and self.result.fields:
            self.params.append("void *out")
            self.values.append(f"Godot.{self.result.buffer}")
            self.types.append(":ptr")

    @property
    def return_type(self):
        if self.result and not self.result.fields:
            return self.result.abi
        return "void"

    def emit_ffi(self, ffi):
        result = self.result.ffi if self.result and self.result.ffi else self.return_type
        ffi.append(f'ffi_func :{self.symbol}, [{", ".join(self.types)}], :{result}')

    def ruby_method(self):
        prefix = "self." if self.singleton else ""
        comparison = " != 0" if self.signature.result == "bool" else ""
        ruby = [
            f'def {prefix}{self.name}({", ".join(self.args)})',
            f'Godot.{self.symbol}({", ".join(self.values)}){comparison}',
        ]
        result = self.result
        if result and result.fields:
            parts = ", ".join(f"Godot.read_{result.buffer}_{f}(Godot.{result.buffer})" for f in result.fields)
            ruby.append(f"Godot::{result.native}.new({parts})")
        return ruby + ["end"]

    def emit_cpp(self, cpp):
        result = self.result
        cpp.extend([f'extern "C" GDE_EXPORT {self.return_type} {self.symbol}({", ".join(self.params)}) {{',
                    f'auto *self = {self.receiver};'])
        call = f'self->{self.name}({", ".join(self.native)})'
        if result and result.ffi == "str":
            call = f"as_utf8(String({call}))"
        if result and result.fields:
            fields = ", ".join(f"double(value.{f})" for f in result.fields)
            cpp.extend([f"{result.native} value = self ? {call} : {result.fallback};",
                        f"{result.abi} parts[] = {{{fields}}};",
                        "std::memcpy(out, parts, sizeof(parts));",
                        "ERR_FAIL_NULL(self);"])
        elif result:
            cpp.extend([f"ERR_FAIL_NULL_V(self, {result.fallback});", f"return {call};"])
        else:
            cpp.extend(["ERR_FAIL_NULL(self);", f"{call};"])
        cpp.append("}")

def emit_value_type(conv, builtin, ffi, ruby):
    members = builtin["members"][:len(conv.fields)]
    cast = "to_i" if conv.component == "int" else "to_f"
    fields = conv.fields
    if (tuple(m["name"] for m in members) != fields or any(m["type"] != conv.component for m in members)
            or not any(c.get("arguments") == members for c in builtin["constructors"])):
        raise ValueError(f"Unsupported {conv.native} layout or constructor")
    ffi.append(f"ffi_buffer :{conv.buffer}, {8 * len(fields)}")
    ffi.extend(f"ffi_read_f64 :read_{conv.buffer}_{f}, {8*i}" for i, f in enumerate(fields))
    ruby.extend([f"class {conv.native}", f'def initialize({", ".join(fields)})'])
    ruby.extend(f"@{f} = {f}.{cast}" for f in fields)
    ruby.append("end")
    for f in fields:
        ruby.extend([f"def {f}", f"@{f}", "end",
                     f"def {f}=(value)", f"@{f} = value.{cast}", "end"])
    ruby.append("end")

def generate_bindings(update):
    api = json.loads(Path("build/extension_api.json").read_text())
    generator = BindingGenerator(api)
    generator.main(update)
    return generator.reserved_names()
