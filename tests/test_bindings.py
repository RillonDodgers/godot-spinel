import unittest
from unittest.mock import patch

from src import bindings


def method(name, args=(), result="void", **flags):
    return dict(name=name, arguments=[dict(name=f"a{i}", type=t) for i, t in enumerate(args)],
                return_value=dict(type=result), **flags)


def generate(methods, properties):
    fields = [dict(name=f, type="float") for f in ("x", "y")]
    vector = dict(name="Vector2", members=fields, constructors=[dict(arguments=fields)])
    classes = [dict(name="Node"), dict(name="Control", inherits="Node"), dict(name="SceneTree"),
               dict(name="Node2D", inherits="Node", methods=methods, properties=properties)]
    files = {}
    bindings.generate(dict(classes=classes, builtin_classes=[vector]), files.__setitem__)
    return files["build/bindings.rb"], files["build/bindings.inc"], files["build/bindings-skipped.txt"]


class BindingsTest(unittest.TestCase):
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
                   method("answer", result="bool"), method("_hidden"), method("class"),
                   method("get_node"), method("valid")]
        methods[0]["arguments"][0]["default_value"] = "0"
        for flag in ("static", "virtual", "vararg"):
            methods.append(method("skip_" + flag, **{"is_" + flag: True}))
        ruby, cpp, report = generate(methods, [])
        self.assertEqual((ruby, cpp, report), generate(methods[::-1], []))
        self.assertIn("def valid(", ruby)
        self.assertEqual(cpp.count('extern "C"'), 1)
        for reason in ("default argument", "Transform2D", "unsupported return bool", "non-public",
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
