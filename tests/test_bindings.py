import unittest
from unittest.mock import patch

from src import api_coverage, bindings


def sample_coverage(api):
    names = [c["name"] for c in api["classes"] if c["name"] in ("Node2D", "Area2D")]
    return api_coverage.coverage(api, bindings.Selection(api, required=names))


def method(name, args=(), result="void", **flags):
    return dict(name=name, arguments=[dict(name=f"a{i}", type=t) for i, t in enumerate(args)],
                return_value=dict(type=result), **flags)


def generate(methods, properties, singletons=()):
    fields = [dict(name=f, type="float") for f in ("x", "y")]
    vector = dict(name="Vector2", members=fields, constructors=[dict(arguments=fields)])
    classes = [dict(name="Node"), dict(name="Control", inherits="Node"), dict(name="SceneTree"),
               dict(name="Node2D", inherits="Node", methods=methods, properties=properties)]
    files = {}
    types = {k: v for k, v in bindings.TYPES.items() if not v.fields or k == "Vector2"}
    api = dict(classes=classes, builtin_classes=[vector], singletons=singletons)
    with patch.multiple(bindings, BASES=("Control",), TYPES=types):
        bindings.BindingGenerator(api, bindings.Selection(api, required=("Node2D",))).main(files.__setitem__)
    return files["build/bindings.rb"], files["build/bindings.inc"], files["build/bindings-skipped.txt"]


class BindingsTest(unittest.TestCase):
    def test_formatting_keeps_spinel_annotation_on_method(self):
        generator = bindings.BindingGenerator({})
        generator.ffi = ["module Godot"]
        generator.ruby = ["#: (Integer) -> Integer", "def self.identity(id)", "id", "end", "end"]
        generator.cpp = ["int next_id(int id) {", "++id;", "return id;", "}"]
        generator.format_sources()
        self.assertIn("  #: (Integer) -> Integer\n  def self.identity(id)", generator.ruby_source)
        self.assertIn("\n    return id;\n", generator.cpp_source)

    def test_shared_accessors_and_read_only(self):
        getter = method("offset", result="Vector2")
        methods = [getter, getter, method("change", ["Vector2"]), method("blend", ["Vector2", "float"], "Vector2")]
        props = [dict(name="offset", type="Vector2", getter="offset"),
                 dict(name="other", type="Vector2", getter="offset", setter="change")]
        ruby, cpp, report = generate(methods, props)
        self.assertEqual(ruby.count("def offset("), 1)
        self.assertNotIn("def offset=", ruby)
        self.assertIn("def other=(value)", ruby)
        self.assertIn("change(value)", ruby)
        self.assertEqual(ruby.count("ffi_func :gs_node2d_offset,"), 1)
        self.assertEqual(cpp.count("gs_node2d_offset("), 1)
        self.assertIn("self->blend(Vector2(arg0_x, arg0_y), arg1)", cpp)
        self.assertIn("class Node2D < Node", ruby)
        self.assertIn("duplicate method", report)

    def test_typed_child_lookups(self):
        classes = [dict(name="SceneTree"), dict(name="Node"), dict(name="CanvasItem", inherits="Node"),
                   dict(name="Control", inherits="CanvasItem"), dict(name="Label", inherits="Control"),
                   dict(name="Node2D", inherits="CanvasItem"), dict(name="Camera2D", inherits="Node2D"),
                   dict(name="Sprite2D", inherits="Node2D"), dict(name="AnimatedSprite2D", inherits="Node2D"),
                   dict(name="BaseButton", inherits="Control"), dict(name="Button", inherits="BaseButton"),
                   dict(name="Timer", inherits="Node")]
        generator = bindings.BindingGenerator(dict(classes=classes, builtin_classes=[]))
        with patch.multiple(bindings, BASES=("SceneTree",), TYPES={}):
            generator.selection = bindings.Selection(generator.api, required=bindings.CHILD_LOOKUPS)
            generator.load_api()
            generator.discover_bindings()
            generator.generate_ruby()
        ruby = "\n".join(generator.ruby)
        for target, name in bindings.CHILD_LOOKUPS.items():
            self.assertEqual(ruby.count(f"def {name}(path)"), 2)
            self.assertIn(f'Godot.gs_child_id(Godot.gs_current_id, ".", path, "{target}")', ruby)
            self.assertIn(f'@path || ".", path, "{target}")', ruby)
            self.assertIn(f"Godot::{target}.new.__bind(id)", ruby)
            self.assertIsNotNone(bindings.name_error(name))
        self.assertIn("return nil if id == 0", ruby)
        self.assertNotIn("script.__bind", ruby)

    def test_named_types_preserve_identity_and_width(self):
        mode = "enum::Body.Mode"
        flags = "bitfield::Mask"
        enums = bindings.named_types(dict(
            classes=[dict(name="Body", enums=[dict(name="Mode", values=[])])],
            global_enums=[dict(name="Mask", is_bitfield=True, values=[dict(name="HIGH", value=1 << 42)])]))
        methods = [method("get_mode", result=mode), method("set_mode", [mode]),
                   method("other", [flags]), method("bad", ["enum::Absent"])]
        props = [dict(name="mode", type="int", getter="get_mode", setter="set_mode"),
                 dict(name="mismatch", type="int", getter="get_mode", setter="other")]
        found, properties, skipped = bindings.discover(dict(name="Body", methods=methods, properties=props), enums)
        self.assertEqual(properties, {"mode": ("get_mode", "set_mode")})
        self.assertEqual(len(skipped), 2)
        self.assertEqual(found["set_mode"].arguments, (mode,))
        for name, native in (("set_mode", "Body::Mode"), ("other", "BitField<Mask>")):
            lines = []
            bindings.MethodBinding("Body", name, found[name], False).emit_cpp(lines)
            self.assertIn(f"static_cast<{native}>(arg0)", "\n".join(lines))
        self.assertTrue(bindings.literal_default(mode, "-1"))
        self.assertTrue(bindings.literal_default(flags, str(1 << 42)))
        self.assertFalse(bindings.literal_default(flags, str(1 << 63)))
        with self.assertRaises(ValueError):
            bindings.named_types(dict(classes=[], global_enums=[
                dict(name="Mask", is_bitfield=True, values=[dict(value=1 << 63)])]))

    def test_empty_string_name_and_signals(self):
        play = method("play", ["StringName"])
        play["arguments"][0]["default_value"] = '&""'
        ruby, _, skipped = generate([play], [])
        self.assertIn('def play(arg0 = "")', ruby)
        self.assertFalse(skipped)
        play["arguments"][0]["default_value"] = '&"idle"'
        self.assertIn("default argument", generate([play], [])[2])
        generator = bindings.BindingGenerator({})
        generator.ruby = []
        generator.emit_class("Timer", bindings.ClassBinding("Node", False, [], {}, {"timeout": 0}))
        self.assertIn('$node_scripts[Godot.gs_current_id].__signal(@native_id, "timeout", 0)', generator.ruby)

    def test_inherited_transform_requires_compatible_visible_getter(self):
        parent = dict(name="CanvasItem", methods=[method("get_transform", result="Transform2D")])
        child = dict(name="Node2D", inherits="CanvasItem", methods=[method("set_transform", ["Transform2D"])],
                     properties=[dict(name="transform", type="Transform2D", getter="get_transform",
                                      setter="set_transform")])
        classes = {"CanvasItem": parent}
        self.assertIn("transform", bindings.discover(child, classes=classes)[1])
        self.assertFalse(bindings.discover(child, classes=classes, enabled=())[1])
        child["methods"].append(method("get_transform", result="Variant"))
        self.assertFalse(bindings.discover(child, classes=classes)[1])
        with self.assertRaises(ValueError):
            bindings.emit_value_type(bindings.TYPES["Rect2"], dict(members=[], constructors=[]), [], [])

    def test_object_results_and_null_defaults(self):
        assign = method("assign", ["Texture2D"])
        assign["arguments"][0]["default_value"] = "null"
        ruby, cpp, skipped = generate([assign, method("hit", result="KinematicCollision2D"),
                                      method("child", result="Control"), method("unknown", result="Resource")], [])
        self.assertIn("def assign(arg0 = nil)", ruby)
        self.assertIn('Godot.object_id_for(arg0, "Texture2D")', ruby)
        self.assertIn("Ref<Texture2D>(arg0_ptr)", cpp)
        self.assertIn("retain_resource(self->hit())", cpp)
        self.assertIn("borrow_node(self->child())", cpp)
        self.assertIn("unsupported return Resource", skipped)
        self.assertFalse(bindings.literal_default("Texture2D", "0"))

    def test_invalid_properties(self):
        methods = [method("read_value", result="float"), method("wrong", ["float"], "float"),
                   method("other", ["Vector2"]), method("occupied")]
        props = [dict(name="wrong_get", type="Vector2", getter="read_value")]
        for name, extra in [("bad_result", dict(setter="wrong")), ("bad_arg", dict(setter="other")),
                            ("missing", dict(setter="absent")), ("indexed", dict(index=0)),
                            ("occupied", {}), ("text", {})]:
            props.append(dict(name=name, type="float", getter="read_value", **extra))
        ruby, _, report = generate(methods, props)
        for prop in props:
            self.assertIn(f".{prop['name']} (property)", report)
        self.assertNotIn("def bad_result", ruby)
        self.assertEqual(ruby.count("def occupied"), 1)

    def test_skips_and_stable_order(self):
        methods = [method("move", ["float"]), method("unsupported", ["Transform2D"]),
                   method("answer", result="Variant"), method("_hidden"), method("class"),
                   method("get_node"), method("valid")]
        methods[0]["arguments"][0]["default_value"] = "INF"
        for flag in ("static", "virtual", "vararg"):
            methods.append(method("skip_" + flag, **{"is_" + flag: True}))
        ruby, cpp, report = generate(methods, [])
        self.assertEqual((ruby, cpp, report), generate(methods[::-1], []))
        self.assertIn("def valid(", ruby)
        self.assertEqual(cpp.count('extern "C"'), 1)
        for reason in ("default argument", "Transform2D", "unsupported return Variant", "non-public",
                       "static", "virtual", "vararg", "get_node", "class"):
            self.assertIn(reason, report)

    def test_new_type_unlocks_property_and_method(self):
        methods = [method("read_angle", result="Angle"), method("turn", ["Angle"])]
        props = [dict(name="angle", type="Angle", getter="read_angle", setter="turn")]
        with patch.dict(bindings.TYPES, Angle=bindings.TYPES["float"]):
            ruby, cpp, report = generate(methods, props)
        self.assertFalse(report)
        self.assertIn("def angle=(value)", ruby)
        self.assertIn("double gs_node2d_read_angle", cpp)

    def test_malformed_schema_fails(self):
        with self.assertRaises(KeyError):
            generate([dict(name="broken", arguments=[{}])], [])

    def test_singleton_defaults_and_conversions(self):
        query = method("pressed", ["StringName", "bool"], "bool")
        query["arguments"][1]["default_value"] = "false"
        ruby, cpp, report = generate([query, method("name_for", ["int"], "String")],
                                     [], [dict(type="Node2D")])
        self.assertEqual(report, "")
        self.assertIn("def self.pressed(arg0, arg1 = false)", ruby)
        self.assertIn("[:str, :int], :int", ruby)
        self.assertIn("[:int64], :str", ruby)
        self.assertNotIn("def get_node_2d", ruby)
        self.assertIn("Node2D::get_singleton()", cpp)
        self.assertIn("StringName(String::utf8(arg0))", cpp)
        self.assertNotIn("ObjectDB", cpp)

    def test_coverage_separates_eligible_and_enabled(self):
        classes = [dict(name="Node2D", methods=[method("rotate", ["float"])]),
                   dict(name="Other", methods=[method("run"), method("bad", result="Variant")])]
        summary, report = sample_coverage(dict(classes=classes))
        self.assertEqual((summary, report), sample_coverage(dict(classes=classes[::-1])))
        self.assertRegex(summary, r"methods\s+2\s+3\s+1")
        self.assertIn("Other.bad (method): unsupported return Variant", report)
        self.assertIn("- Variant", report)

    def test_signal_discovery_and_exclusions(self):
        cls = dict(name="Area2D", signals=[
            dict(name="hidden"), dict(name="body_entered", arguments=[dict(type="Node2D")]),
            dict(name="area_entered", arguments=[dict(type="Area2D")]),
            dict(name="shape", arguments=[dict(type="Node2D"), dict(type="int")]),
            dict(name="event", arguments=[dict(type="InputEvent")]),
            dict(name="queue_free"), dict(name="position"), dict(name="move")])
        signals, skipped = bindings.discover_signals(cls, {"move"}, {"position"})
        self.assertEqual(signals, {"hidden": 0, "body_entered": 1, "area_entered": 1})
        self.assertEqual(len(skipped), 5)
        summary, report = sample_coverage(dict(classes=[cls]))
        self.assertRegex(summary, r"signals\s+5\s+8\s+5")
        self.assertIn("Area2D.event (signal): unsupported signal arguments InputEvent", report)
