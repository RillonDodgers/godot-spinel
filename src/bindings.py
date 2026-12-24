"""Generate the supported subset of Godot's extension API for Spinel."""
from dataclasses import dataclass
import json
from pathlib import Path
import re
import subprocess

from .binding_rbs import render
from .selection import BASES, DEMO_LOOKUPS, RETAINED, PROFILES, Selection, profile
from .candidates import lookup, header


CHILD_LOOKUPS = {name: lookup(name) for name in DEMO_LOOKUPS}
# Ruby keywords, core object operations and handwritten helpers in game.rb.
RESERVED = set("""
alias and begin break case class def defined do else elsif end ensure false for if
in module next nil not or redo rescue retry return self super then true undef
unless until when while yield initialize clone dup inspect send method methods
object_id hash freeze display extend public_send raise puts print require to_s
text script_path class_name set_process set_script get_node add_scene quit queue_free spawn_scene
""".split()).union(CHILD_LOOKUPS.values())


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

    @property
    def components(self):
        if self.component == "Vector2":
            return tuple(f"{field}.{axis}" for field in self.fields for axis in ("x", "y"))
        return self.fields

    def cpp_components(self):
        if self.native == "Transform2D":
            return [f"value[{i}].{axis}" for i in range(3) for axis in ("x", "y")]
        return [f"value.{field}" for field in self.components]

    def ruby_arg(self, name):
        return f"({name} ? 1 : 0)" if self.native == "bool" else name

    def cpp_arg(self, name):
        if self.ffi == "int64" and self.native != "int64_t":
            return f"static_cast<{self.native}>({name})"
        if self.ffi == "str":
            return f"{self.native}(String::utf8({name}))"
        return name


BORROWED = ("Node", "Control")
REFERENCES = BORROWED + RETAINED

TYPES = {
    **{name: Conversion(name, "uint64_t", "0", ffi="uint64") for name in REFERENCES},
    "bool": Conversion("bool", "int", "0"),
    "int": Conversion("int64_t", "int64_t", "0", ffi="int64"),
    "String": Conversion("String", "const char *", '""', ffi="str"),
    "StringName": Conversion("StringName", "const char *", '""', ffi="str"),
    "Rect2": Conversion("Rect2", "double", "Rect2()", ("position", "size"), "rect_out", component="Vector2"),
    "Transform2D": Conversion("Transform2D", "double", "Transform2D()", ("x", "y", "origin"), "transform_out",
                              component="Vector2"),
    "Vector2i": Conversion("Vector2i", "double", "Vector2i()", ("x", "y"), "v2i_out", component="int"),
    "Vector3": Conversion("Vector3", "double", "Vector3()", ("x", "y", "z"), "v3_out"),
    "Color": Conversion("Color", "double", "Color()", ("r", "g", "b", "a"), "color_out"),
    "float": Conversion("double", "double", "0.0"),
    "Vector2": Conversion("Vector2", "double", "Vector2()", ("x", "y"), "vector_out"),
}


NAMED = ("enum::", "bitfield::")


def named_types(api):
    groups = [("", api.get("global_enums", []))]
    groups.extend((cls["name"] + ".", cls.get("enums", [])) for cls in api["classes"])
    result = {}
    for prefix, enums in groups:
        for enum in enums:
            flags = enum.get("is_bitfield", False)
            name = prefix + enum["name"]
            key = NAMED[int(flags)] + name
            if any(not -(1 << 63) <= item["value"] < (1 << 63) for item in enum["values"]):
                raise ValueError(f"{name} exceeds signed 64-bit ABI")
            result[key] = enum["values"]
    return result


def conversion(kind):
    if kind.startswith(NAMED):
        name = kind.split("::")[1].replace(".", "::")
        native = f"BitField<{name}>" if kind.startswith("bitfield::") else name
        return Conversion(native, "int64_t", "0", ffi="int64")
    return TYPES[kind]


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
    def __init__(self, api, selection=None):
        self.selection = selection
        self.api = api
        self.bindings = {}
        self.report = []
        self.chunks = []
        self.start = 0

    def main(self, update):
        self.load_api()
        self.discover_bindings()
        self.generate_ruby()
        self.generate_cpp()
        self.format_sources()
        self.write_files(update)

    def load_api(self):
        self.selection = self.selection or Selection(self.api, PROFILES[profile()])
        self.enums = named_types(self.api)
        self.classes = index(self.api["classes"])
        self.builtins = index(self.api["builtin_classes"])
        self.singletons = {entry["type"] for entry in self.api.get("singletons", [])}

    def discover_bindings(self):
        for owner in [*BASES, *self.selection.targets]:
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
        if owner in self.selection.targets:
            lookups = self.selection.lookups.values()
            methods, properties, skipped = discover(cls, self.enums, self.classes, self.selection.targets, lookups)
            self.selection.dependencies(methods)
            self.report.extend(skipped)
            signals, skipped = discover_signals(cls, methods, properties, lookups)
            if singleton:
                skipped.extend(singleton_exclusions(owner, signals))
                signals = {}
            self.report.extend(skipped)
        wrappers = [MethodBinding(owner, name, sig, singleton) for name, sig in methods.items()]
        self.bindings[owner] = ClassBinding(parent, singleton, wrappers, properties, signals)

    def generate_ruby(self):
        self.ffi = ["module Godot", "ffi_func :gs_current_id, [], :uint64"]
        self.ffi.append("ffi_func :gs_child_id, [:uint64, :str, :str, :str], :uint64")
        self.ruby = []
        for name, conversion in TYPES.items():
            if conversion.fields:
                emit_value_type(conversion, self.builtins[name], self.ffi, self.ruby)
        self.fixed_ffi = len(self.ffi)
        for owner, binding in self.bindings.items():
            self.emit_class(owner, binding)
        used = {kind for binding in self.bindings.values() for method in binding.methods
                for kind in (*method.signature.arguments, method.signature.result) if kind in self.enums}
        self.used_enums = {kind.split("::")[1]: self.enums[kind] for kind in sorted(used)}
        for qualified, values in self.used_enums.items():
            scope, _, name = qualified.rpartition(".")
            if scope:
                self.ruby.append(f"class {scope}")
            self.ruby.append(f"module {name}")
            self.ruby.extend(f"{item['name']} = {item['value']}" for item in values)
            self.ruby.append("end")
            if scope:
                self.ruby.append("end")
        self.ruby.append("end")

    def emit_class(self, owner, binding):
        parent = binding.parent
        self.ruby.append(f"class {owner}" + (f" < {parent}" if parent else ""))
        if owner in ("Node", "SceneTree"):
            self.emit_child_lookups(owner)
        if owner == "Object":
            self.ruby.extend(["def __bind(id)", "@native_id = id", "self", "end",
                              "def __native_id", "@native_id", "end"])
        if owner == "Node":
            self.ruby.extend([
                "def __bind(id)",
                "@native_id = id",
                '@path = "."',
                "@connections = []",
                "self",
                "end",
            ])
        for name, arity in binding.signals.items():
            self.wrapper(name, [
                f"def {name}",
                f'$node_scripts[Godot.gs_current_id].__signal(@native_id, "{name}", {arity})',
                "end",
            ])
        for method in binding.methods:
            method.emit_ffi(self.ffi)
            self.wrapper(method.name, method.ruby_method(), method.symbol)
        self.emit_properties(binding.properties, binding.singleton)
        self.ruby.append("end")

    def wrapper(self, name, lines, symbol=None):
        self.flush_required()
        self.chunks.append([name, symbol, self.ffi[-1] if symbol else "", "\n".join(lines)])
        self.ruby.extend(lines)
        self.start = len(self.ruby)

    def flush_required(self):
        # Class shells, value types, enums and identity helpers are unconditional.
        if self.start < len(self.ruby):
            self.chunks.append(["", None, "", "\n".join(self.ruby[self.start:])])
            self.start = len(self.ruby)

    def compiler_index(self):
        self.flush_required()
        properties = [(key, getter, setter) for binding in self.bindings.values()
                      for key, (getter, setter) in binding.properties.items()]
        return dict(ffi=self.ffi[:self.fixed_ffi], chunks=self.chunks, properties=properties)

    def emit_child_lookups(self, owner):
        root = 'Godot.gs_current_id, "."' if owner == "SceneTree" else '@native_id || Godot.gs_current_id, @path || "."'
        for target, name in self.selection.lookups.items():
            if target not in self.bindings or self.bindings[target].singleton:
                continue
            # An attached script may declare a less specific base than its native node.
            self.wrapper(name, [
                f"def {name}(path)",
                f'id = Godot.gs_child_id({root}, path, "{target}")',
                "return nil if id == 0",
                "script = $node_scripts[id]",
                f"return script if script.is_a?(Godot::{target})",
                f"Godot::{target}.new.__bind(id)",
                "end",
            ])

    def emit_properties(self, properties, singleton):
        prefix = "self." if singleton else ""
        for key, (getter, setter) in properties.items():
            if key != getter:
                self.wrapper(key, [f"def {prefix}{key}", f"{getter}()", "end"])
            if setter:
                self.wrapper(key, [f"def {prefix}{key}=(value)", f"{setter}(value)", "end"])

    def generate_cpp(self):
        self.cpp = []
        for name in sorted(self.selection.headers):
            self.cpp.append(f"#include <godot_cpp/classes/{header(name)}>")
        for binding in self.bindings.values():
            for method in binding.methods:
                method.emit_cpp(self.cpp)

    def format_sources(self):
        self.ruby_source = format_source(self.ffi + self.ruby, "rufo", "--simple-exit")
        self.cpp_source = format_source(self.cpp, "clang-format", "--style=file:.clang-format",
                                        "--assume-filename=bindings.cpp", "--fail-on-incomplete-format")

    def write_files(self, update):
        update("build/bindings-skipped.txt", "".join(line + "\n" for line in self.report))
        update("build/bindings.rb", self.ruby_source)
        update("build/wrappers.json", json.dumps(self.compiler_index()))
        update("build/bindings.inc", self.cpp_source)
        metadata = (self.bindings, TYPES, self.selection.lookups, REFERENCES, self.used_enums)
        update("build/bindings.rbs", render(*metadata))
        update("build/spinel.rbs", render(*metadata, pins=True))

    def reserved_names(self):
        reserved = {}
        for base in BASES:
            names = {"export", *self.selection.lookups.values()}
            owner = base
            while owner:
                cls = self.classes[owner]
                for key in ("methods", "properties", "signals"):
                    names.update(member["name"] for member in cls.get(key, []))
                owner = cls.get("inherits")
            reserved[base] = names
        return reserved

def literal_default(kind, value):
    if kind in REFERENCES:
        return value == "null"
    if kind == "StringName":
        return value == '&""'
    if kind == "bool":
        return value in ("true", "false")
    if kind == "int" or kind.startswith(NAMED):
        return bool(re.fullmatch(r"-?(0|[1-9][0-9]*)", value)) and -(1 << 63) <= int(value) < (1 << 63)
    return kind == "float" and bool(re.fullmatch(r"-?[0-9]+(?:[.][0-9]+)?(?:[eE][+-]?[0-9]+)?", value))


def index(items):
    return {item["name"]: item for item in items}


def name_error(name, lookups=()):
    if not re.fullmatch(r"[a-z][a-z0-9_]*", name):
        return "non-public or invalid name"
    if name in RESERVED or name in lookups:
        return "reserved Ruby or helper name"


def method_error(method, signature, enums):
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
        if arg["type"] not in TYPES and arg["type"] not in enums:
            return f"unsupported argument {arg['name']} ({arg['type']})"
    if signature.result != "void" and signature.result not in TYPES and signature.result not in enums:
        return f"unsupported return {signature.result}"


def property_error(prop, methods):
    kind = prop["type"]
    if "index" in prop:
        return "indexed property"
    if kind not in TYPES:
        return f"unsupported type {kind}"
    getter = prop.get("getter")
    read = methods.get(getter)
    if kind == "int" and read and read.result.startswith(NAMED):
        kind = read.result
    if read != Signature((), kind):
        return f"missing or incompatible getter {getter}"
    setter = prop.get("setter")
    if setter and methods.get(setter) != Signature((kind,), "void"):
        return f"missing or incompatible setter {setter}"
    if prop["name"] in methods and prop["name"] != getter:
        return "name conflicts with method"


def discover(cls, enums=(), classes=None, enabled=None, lookups=()):
    methods, properties, skipped = {}, {}, []
    for method in sorted(cls.get("methods", []), key=lambda m: m["name"]):
        name = method["name"]
        args = method.get("arguments", [])
        signature = Signature(tuple(a["type"] for a in args),
                              method.get("return_value", {"type": "void"})["type"],
                              tuple(a["default_value"] for a in args if "default_value" in a))
        reason = name_error(name, lookups) or method_error(method, signature, enums)
        if name in methods:
            reason = "duplicate method"
        if reason:
            skipped.append(f"{cls['name']}.{name} (method): {reason}")
        else:
            methods[name] = signature

    accessors = methods.copy()
    seen = {m["name"] for m in cls.get("methods", [])}
    parent = cls.get("inherits")
    while classes and parent in classes:
        ancestor = classes[parent]
        if enabled is None or parent in enabled:
            inherited, _, _ = discover(ancestor, enums, lookups=lookups)
            accessors.update((name, sig) for name, sig in inherited.items() if name not in seen)
        seen.update(m["name"] for m in ancestor.get("methods", []))
        parent = ancestor.get("inherits")
    for prop in sorted(cls.get("properties", []), key=lambda p: p["name"]):
        name = prop["name"]
        reason = name_error(name, lookups) or property_error(prop, accessors)
        if name in properties:
            reason = "duplicate property"
        if reason:
            skipped.append(f"{cls['name']}.{name} (property): {reason}")
        else:
            properties[name] = (prop["getter"], prop.get("setter"))
    return methods, properties, skipped


def discover_signals(cls, methods, properties, lookups=()):
    signals, skipped = {}, []
    for signal in sorted(cls.get("signals", []), key=lambda item: item["name"]):
        name = signal["name"]
        args = tuple(arg["type"] for arg in signal.get("arguments", []))
        reason = name_error(name, lookups)
        if name in methods or name in properties or name in signals:
            reason = "name conflicts with another member"
        elif args not in ((), ("Node2D",), ("Area2D",)):
            reason = "unsupported signal arguments " + ", ".join(args)
        if reason:
            skipped.append(f"{cls['name']}.{name} (signal): {reason}")
        else:
            signals[name] = len(args)
    return signals, skipped


def singleton_exclusions(owner, signals):
    return [f"{owner}.{name} (signal): singleton has no attachment owner" for name in signals]


class MethodBinding:
    def __init__(self, owner, name, signature, singleton):
        self.owner = owner
        self.name = name
        self.signature = signature
        self.singleton = singleton
        self.symbol = f"gs_{owner.lower()}_{name}"
        self.result = None if signature.result == "void" else conversion(signature.result)
        self.params = []
        self.types = []
        self.values = []
        self.native = []
        self.checks = []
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
            conv = conversion(kind)
            if kind in REFERENCES:
                self.params.append(f"uint64_t {key}")
                self.types.append(":uint64")
                self.values.append(f'Godot.object_id_for({key}, "{kind}")')
                self.checks.append(f"auto *{key}_ptr = Object::cast_to<{kind}>(ObjectDB::get_instance({key}));")
                self.checks.append(f"if ({key} && !{key}_ptr) self = nullptr;")
                self.native.append(f"Ref<{kind}>({key}_ptr)" if kind in RETAINED else f"{key}_ptr")
                continue
            parts = [f"{key}_{f.replace('.', '_')}" for f in conv.components] or [key]
            self.values.extend([f"{key}.{f}" for f in conv.components] or [conv.ruby_arg(key)])
            self.native.append(f'{conv.native}({", ".join(parts)})' if conv.fields else conv.cpp_arg(key))
            self.params.extend(f"{conv.abi} {p}" for p in parts)
            self.types.extend([f":{conv.ffi or conv.abi}"] * len(parts))
        defaults = self.signature.defaults
        for i, default in enumerate(defaults, len(self.args) - len(defaults)):
            if default == '&""':
                default = '""'
            if default == "null":
                default = "nil"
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
        if self.signature.result in REFERENCES:
            ruby[-1] = "id = " + ruby[-1]
            ruby.append("return nil if id == 0")
            if result.native in BORROWED:
                ruby.extend(["script = $node_scripts[id]", f"return script if script.is_a?(Godot::{result.native})"])
            ruby.append(f"Godot::{result.native}.new.__bind(id)")
        if result and result.fields:
            reads = [f"Godot.read_{result.buffer}_{f.replace('.', '_')}(Godot.{result.buffer})"
                     for f in result.components]
            if result.component == "Vector2":
                reads = [f"Godot::Vector2.new({x}, {y})" for x, y in zip(reads[::2], reads[1::2])]
            parts = ", ".join(reads)
            ruby.append(f"Godot::{result.native}.new({parts})")
        return ruby + ["end"]

    def emit_cpp(self, cpp):
        result = self.result
        cpp.extend([f'extern "C" GDE_EXPORT {self.return_type} {self.symbol}({", ".join(self.params)}) {{',
                    f'auto *self = {self.receiver};'])
        cpp.extend(self.checks)
        call = f'self->{self.name}({", ".join(self.native)})'
        if self.signature.result in RETAINED:
            call = f"retain_resource({call})"
        if self.signature.result in BORROWED:
            call = f"borrow_node({call})"
        if self.signature.result.startswith(NAMED):
            call = f"static_cast<int64_t>({call})"
        if result and result.ffi == "str":
            call = f"as_utf8(String({call}))"
        if result and result.fields:
            fields = ", ".join(f"double({f})" for f in result.cpp_components())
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
    constructor = members
    if conv.native == "Transform2D":
        constructor = [dict(name=f, type="Vector2") for f in ("x_axis", "y_axis", "origin")]
    if (tuple(m["name"] for m in members) != fields or any(m["type"] != conv.component for m in members)
            or not any(c.get("arguments") == constructor for c in builtin["constructors"])):
        raise ValueError(f"Unsupported {conv.native} layout or constructor")
    ffi.append(f"ffi_buffer :{conv.buffer}, {8 * len(conv.components)}")
    ffi.extend(f"ffi_read_f64 :read_{conv.buffer}_{f.replace('.', '_')}, {8*i}"
               for i, f in enumerate(conv.components))
    ruby.extend([f"class {conv.native}", f'def initialize({", ".join(fields)})'])
    def copy(value):
        if conv.component == "Vector2":
            return f"Godot::Vector2.new({value}.x, {value}.y)"
        return f"{value}.{cast}"

    ruby.extend(f"@{f} = {copy(f)}" for f in fields)
    ruby.append("end")
    for f in fields:
        ruby.extend([f"def {f}", f"@{f}", "end",
                     f"def {f}=(value)", f"@{f} = {copy('value')}", "end"])
    ruby.append("end")

def generate_bindings(update):
    api = json.loads(Path("build/extension_api.json").read_text())
    generator = BindingGenerator(api)
    generator.main(update)
    update("build/profile.json", json.dumps(generator.selection.native(), indent=2) + "\n")
    return generator.reserved_names()
