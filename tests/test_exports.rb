require "minitest/autorun"
require_relative "../src/exports"

class ExportTest < Minitest::Test
  def test_inferred_literals_and_order
    props = Spinel.parse_exports(<<~SOURCE, "player.rb", [])

      export :speed, default: 360.0 # pixels per second
      export :points, default: -7
      export :enabled, default: false
      export :caption, default: "Coins # "
      export :title, default: 'Level "A"'
      # export :disabled, default: true
    SOURCE
    assert_equal %w[float int bool string string], props.map(&:kind)
    assert_equal '"Coins # "', props[3].default
    assert_includes props[4].declaration, 'Level "A"'
    assert_includes props[0].accessors(3, 1).join("\n"), "def speed=(value)"
  end

  def test_duplicate_and_conflicting_exports
    declaration = "export :speed, default: 10"
    [[declaration, ["speed"]], [declaration + "\n" + declaration, []], [declaration + "\ndef speed=(value)", []]].each do |source, reserved|
      error = assert_raises(ArgumentError) { Spinel.parse_exports(source, "player.rb", reserved) }
      assert_match(/duplicate or reserved/, error.message)
    end
  end

  def test_malformed_and_nonliteral_defaults
    ["speed, default: 3", ":speed", ":speed, default: 1 + 2", ":speed, default: nil", ':speed, default: "#{foo}"',
     ":speed, default: 1.0e999", ":speed, default: 9223372036854775808"].each do |arg|
      error = assert_raises(ArgumentError) { Spinel.parse_exports("# header\nexport " + arg, "player.rb", []) }
      assert_includes error.message, "player.rb:2:"
    end
  end
end
