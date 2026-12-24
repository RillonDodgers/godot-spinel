import unittest

from src.exports import parse_exports


class ExportTest(unittest.TestCase):
    def test_inferred_literals_and_order(self):
        props = parse_exports("""
  export :speed, default: 360.0 # pixels per second
  export :points, default: -7
  export :enabled, default: false
  export :caption, default: "Coins # "
  export :title, default: 'Level "A"'
  # export :disabled, default: true
""", "player.rb", set())
        self.assertEqual([p.kind for p in props], ["float", "int", "bool", "string", "string"])
        self.assertEqual(props[3].default, '"Coins # "')
        self.assertIn('Level "A"', props[4].declaration)
        self.assertIn("def speed=(value)", "\n".join(props[0].accessors(3, 1)))

    def test_duplicate_and_conflicting_exports(self):
        declaration = "export :speed, default: 10"
        for source, reserved in [(declaration, {"speed"}),
                                 (declaration + "\n" + declaration, set()),
                                 (declaration + "\ndef speed=(value)", set())]:
            with self.subTest(source=source), self.assertRaisesRegex(ValueError, "duplicate or reserved"):
                parse_exports(source, "player.rb", reserved)

    def test_malformed_and_nonliteral_defaults(self):
        for arg in ["speed, default: 3", ":speed", ":speed, default: 1 + 2",
                    ":speed, default: nil", ':speed, default: "#{foo}"',
                    ":speed, default: 1.0e999", ":speed, default: 9223372036854775808"]:
            with self.subTest(arg=arg), self.assertRaisesRegex(ValueError, "player.rb:2:"):
                parse_exports("# header\nexport " + arg, "player.rb", set())
