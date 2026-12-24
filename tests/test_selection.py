import unittest

from src.api_coverage import coverage as measure
from src.selection import Selection


def coverage(api):
    return measure(api, Selection(api, required=()))


class CandidateTest(unittest.TestCase):
    def test_receivers_and_dependencies(self):
        classes = [dict(name="Node"), dict(name="Control", inherits="Node", methods=[dict(name="go")]),
                   dict(name="Panel", inherits="Control", methods=[dict(name="class")]),
                   dict(name="Broken", inherits="Missing"), dict(name="Editor", api_type="editor"),
                   dict(name="Unknown"), dict(name="Asset", is_refcounted=True)]
        summary, report = coverage(dict(classes=classes))
        self.assertEqual((summary, report), coverage(dict(classes=classes[::-1])))
        for reason in ("missing ancestor Missing", "no borrowed receiver", "no retained conversion",
                       "editor-only API", "inherited only", "conflicts=Panel.class", "panel.hpp"):
            self.assertIn(reason, report)


class SelectionTest(unittest.TestCase):
    def setUp(self):
        self.api = dict(classes=[dict(name="Node"), dict(name="Gauge", inherits="Node"),
                                 dict(name="Meter2D", inherits="Gauge"), dict(name="Modes")])

    def resolve(self, *names):
        from unittest.mock import patch
        with patch.dict("src.selection.FAMILIES", batch=names):
            return Selection(self.api, ["batch"], required=())

    def test_added_and_removed_family(self):
        from src.bindings import Signature
        selected = self.resolve("Meter2D")
        selected.dependencies({"get_mode": Signature((), "enum::Modes.Mode")})
        self.assertEqual(selected.lookups, {"Gauge": "get_gauge", "Meter2D": "get_meter_2d"})
        self.assertEqual(selected.native(())["enabled_classes"], ["Gauge", "Meter2D", "Modes", "Node"])
        self.assertEqual(self.resolve().native(())["enabled_classes"], [])
        self.assertEqual(self.resolve().lookups, {})

    def test_missing_and_conflicting_dependencies(self):
        from src.bindings import Signature
        selected = self.resolve("Meter2D")
        selected.dependencies({"run": Signature(("enum::Absent.Mode",), "void")})
        with self.assertRaisesRegex(ValueError, "Absent"):
            selected.native(())
        self.api["classes"][1]["methods"] = [dict(name="get_meter_2d")]
        _, report = measure(self.api, self.resolve("Meter2D"))
        self.assertIn("Gauge.get_meter_2d (method): reserved", report)
        with self.assertRaisesRegex(ValueError, "no borrowed receiver"):
            self.resolve("Modes")

    def test_descendants_are_deterministic_and_exclude_editor(self):
        self.api["classes"].extend([dict(name="EditorMeter", inherits="Gauge", api_type="editor"),
                                    dict(name="Dial", inherits="Gauge")])
        selected = self.resolve("Gauge+")
        self.api["classes"].reverse()
        self.assertEqual(selected.targets, ["Gauge", "Dial", "Meter2D"])
        self.assertEqual(selected.targets, self.resolve("Gauge+").targets)
        with self.assertRaisesRegex(ValueError, "editor-only"):
            self.resolve("EditorMeter")

    def test_duplicate_lookup_and_missing_ancestor(self):
        self.api["classes"].extend([dict(name="Meter2d", inherits="Gauge"),
                                    dict(name="Lost", inherits="Absent")])
        with self.assertRaisesRegex(ValueError, "conflicting lookup"):
            self.resolve("Meter2D", "Meter2d")
        with self.assertRaisesRegex(ValueError, "missing ancestor"):
            self.resolve("Lost")
