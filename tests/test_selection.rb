require "minitest/autorun"
require_relative "../src/api_coverage"

class CandidateTest < Minitest::Test
  def measure(classes)
    api = { "classes" => classes }
    Spinel.coverage(api, Spinel::Selection.new(api, [], []))
  end

  def test_receivers_and_dependencies
    classes = [{ "name" => "Node" }, { "name" => "Control", "inherits" => "Node", "methods" => [{ "name" => "go" }] },
               { "name" => "Panel", "inherits" => "Control", "methods" => [{ "name" => "class" }] },
               { "name" => "Broken", "inherits" => "Missing" }, { "name" => "Editor", "api_type" => "editor" },
               { "name" => "Unknown" }, { "name" => "Asset", "is_refcounted" => true }]
    summary, report = measure(classes)
    assert_equal [summary, report], measure(classes.reverse)
    ["missing ancestor Missing", "no borrowed receiver", "no retained conversion", "editor-only API", "inherited only", "conflicts=Panel.class", "panel.hpp"].each { assert_includes report, it }
  end
end

class SelectionTest < Minitest::Test
  include Spinel

  def setup
    @api = { "classes" => [{ "name" => "Node" }, { "name" => "Gauge", "inherits" => "Node" }, { "name" => "Meter2D", "inherits" => "Gauge" }, { "name" => "Modes" }] }
  end

  def resolve(*names)
    FAMILIES["batch"] = names
    Selection.new(@api, ["batch"], [])
  ensure
    FAMILIES.delete("batch")
  end

  def test_added_and_removed_family
    selected = resolve("Meter2D")
    selected.dependencies({ "get_mode" => Signature.new([], "enum::Modes.Mode") })
    assert_equal({ "Gauge" => "get_gauge", "Meter2D" => "get_meter_2d" }, selected.lookups)
    assert_equal %w[Gauge Meter2D Modes Node], selected.native([])["enabled_classes"]
    assert_empty resolve.native([])["enabled_classes"]
    assert_empty resolve.lookups
  end

  def test_missing_and_conflicting_dependencies
    selected = resolve("Meter2D")
    selected.dependencies({ "run" => Signature.new(["enum::Absent.Mode"], "void") })
    assert_includes assert_raises(ArgumentError) { selected.native([]) }.message, "Absent"
    @api["classes"][1]["methods"] = [{ "name" => "get_meter_2d" }]
    assert_includes Spinel.coverage(@api, resolve("Meter2D")).last, "Gauge.get_meter_2d (method): reserved"
    assert_includes assert_raises(ArgumentError) { resolve("Modes") }.message, "no borrowed receiver"
  end

  def test_descendants_are_deterministic_and_exclude_editor
    @api["classes"].push({ "name" => "EditorMeter", "inherits" => "Gauge", "api_type" => "editor" }, { "name" => "Dial", "inherits" => "Gauge" })
    selected = resolve("Gauge+")
    @api["classes"].reverse!
    assert_equal %w[Gauge Dial Meter2D], selected.targets
    assert_equal selected.targets, resolve("Gauge+").targets
    assert_includes assert_raises(ArgumentError) { resolve("EditorMeter") }.message, "editor-only"
  end

  def test_duplicate_lookup_and_missing_ancestor
    @api["classes"].push({ "name" => "Meter2d", "inherits" => "Gauge" }, { "name" => "Lost", "inherits" => "Absent" })
    assert_includes assert_raises(ArgumentError) { resolve("Meter2D", "Meter2d") }.message, "conflicting lookup"
    assert_includes assert_raises(ArgumentError) { resolve("Lost") }.message, "missing ancestor"
  end
end
