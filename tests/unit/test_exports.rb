require "minitest/autorun"
require_relative "../../src/exports"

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
    speed, _, _, caption, title = props
    assert_equal '"Coins # "', caption.default
    assert_includes title.declaration, 'Level "A"'
    assert_includes speed.accessors(3, 1).join("\n"), "def speed=(value)"
  end

  def test_reserved_export
    assert_conflict "export :speed, default: 10", reserved: ["speed"]
  end

  def test_duplicate_export
    assert_conflict "export :speed, default: 10\nexport :speed, default: 10"
  end

  def test_conflicting_setter
    assert_conflict "export :speed, default: 10\ndef speed=(value)"
  end

  def test_missing_symbol
    assert_invalid_export "speed, default: 3"
  end

  def test_missing_default
    assert_invalid_export ":speed"
  end

  def test_expression_default
    assert_invalid_export ":speed, default: 1 + 2"
  end

  def test_nil_default
    assert_invalid_export ":speed, default: nil"
  end

  def test_interpolated_default
    assert_invalid_export ':speed, default: "#{foo}"'
  end

  def test_float_overflow
    assert_invalid_export ":speed, default: 1.0e999"
  end

  def test_integer_overflow
    assert_invalid_export ":speed, default: 9223372036854775808"
  end

  private

  def assert_conflict(source, reserved: [])
    error = assert_raises(ArgumentError) { Spinel.parse_exports(source, "player.rb", reserved) }
    assert_match(/duplicate or reserved/, error.message)
  end

  def assert_invalid_export(arguments)
    source = "# header\nexport #{arguments}"
    error = assert_raises(ArgumentError) { Spinel.parse_exports(source, "player.rb", []) }
    assert_includes error.message, "player.rb:2:"
  end
end
