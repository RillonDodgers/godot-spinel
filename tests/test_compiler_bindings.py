"""Verify compiler input selection against the actual wrapper emitter."""
import unittest
from unittest.mock import patch

from src import bindings
from src.generate import compiler_bindings


class CompilerBindingsTest(unittest.TestCase):
    def setUp(self):
        generator = bindings.BindingGenerator({})
        generator.selection = bindings.Selection({"classes": []}, required=())

        def method(owner, name):
            return bindings.MethodBinding(owner, name, bindings.Signature((), "int", ()), False)

        generator.bindings = {
            "Base": bindings.ClassBinding(None, False, [method("Base", "read_value")], {}, {}),
            "Child": bindings.ClassBinding("Base", False, [method("Child", "other")],
                                           {"value": ("read_value", None)}, {"ready": 0}),
            "Sibling": bindings.ClassBinding(None, False, [method("Sibling", "read_value")], {}, {}),
        }
        generator.enums = {}
        with patch.object(bindings, "TYPES", {"int": bindings.TYPES["int"]}):
            generator.generate_ruby()
        self.index = generator.compiler_index()
        self.full = "\n".join(generator.ffi + generator.ruby) + "\n"

    def test_inherited_property_includes_all_matching_receivers_and_ffi(self):
        ruby = compiler_bindings(self.index, "node.value", "ready.connect")
        for owner in ("base", "sibling"):
            self.assertIn(f"ffi_func :gs_{owner}_read_value,", ruby)
            self.assertIn(f"Godot.gs_{owner}_read_value(", ruby)
        self.assertIn("class Child < Base", ruby)
        self.assertIn("def ready", ruby)
        self.assertNotIn("other", ruby)

    def test_direct_ffi_and_property_removal(self):
        ruby = compiler_bindings(self.index, "Godot.gs_child_other(1)", "")
        self.assertIn("ffi_func :gs_child_other,", ruby)
        self.assertNotIn("read_value", ruby)
        self.assertNotIn("def ready", ruby)

    def test_dynamic_lookup_preserves_every_wrapper_in_order(self):
        self.assertEqual(compiler_bindings(self.index, "node.public_send(name)", ""), self.full)
