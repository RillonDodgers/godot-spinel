require "minitest/autorun"
require_relative "../../src/api_coverage"
require_relative "../support/api_fixtures"
require_relative "../support/registry"

class CandidateTest < Minitest::Test
  include ApiFixtures

  def test_receivers_and_dependencies
    classes = [
      api_class("Node"),
      api_class("Control", inherits: "Node", methods: [api_method("go")]),
      api_class("Panel", inherits: "Control", methods: [api_method("class")]),
      api_class("Broken", inherits: "Missing"),
      api_class("Editor", api_type: "editor"),
      api_class("Unknown"),
      api_class("Asset", is_refcounted: true),
    ]

    summary, report = measure(classes)
    assert_equal [summary, report], measure(classes.reverse)
    assert_includes report, "missing ancestor Missing"
    assert_includes report, "no borrowed receiver"
    assert_includes report, "no retained conversion"
    assert_includes report, "editor-only API"
    assert_includes report, "inherited only"
    assert_includes report, "conflicts=Panel.class"
    assert_includes report, "panel.hpp"
  end

  private

  def measure(classes)
    api = { "classes" => classes }
    Spinel.coverage(api, Spinel::Selection.new(api, [], []))
  end
end

class SelectionTest < Minitest::Test
  include ApiFixtures
  include Registry

  def test_added_and_removed_family
    selected = resolve("Meter2D")
    selected.dependencies("get_mode" => Spinel::Signature.new([], "enum::Modes.Mode"))
    assert_equal({ "Gauge" => "get_gauge", "Meter2D" => "get_meter_2d" }, selected.lookups)
    assert_equal %w[Gauge Meter2D Modes Node], selected.native([])["enabled_classes"]

    removed = resolve
    assert_empty removed.native([])["enabled_classes"]
    assert_empty removed.lookups
  end

  def test_missing_enum_dependency
    selected = resolve("Meter2D")
    selected.dependencies("run" => Spinel::Signature.new(["enum::Absent.Mode"], "void"))
    error = assert_raises(ArgumentError) { selected.native([]) }
    assert_includes error.message, "Absent"
  end

  def test_child_lookup_reserves_the_parent_method
    api = meter_hierarchy(gauge_methods: [api_method("get_meter_2d")])
    _, report = Spinel.coverage(api, resolve("Meter2D", api:))
    assert_includes report, "Gauge.get_meter_2d (method): reserved"
  end

  def test_missing_borrowed_receiver
    assert_selection_error "no borrowed receiver", "Modes"
  end

  def test_descendants_are_deterministic_and_exclude_editor
    api = meter_hierarchy(editor_meter, api_class("Dial", inherits: "Gauge"))
    reversed = { "classes" => api.fetch("classes").reverse }

    targets = resolve("Gauge+", api:).targets
    assert_equal %w[Gauge Dial Meter2D], targets
    assert_equal targets, resolve("Gauge+", api: reversed).targets
  end

  def test_explicit_editor_class_is_rejected
    assert_selection_error "editor-only", "EditorMeter", api: meter_hierarchy(editor_meter)
  end

  def test_duplicate_lookup
    api = meter_hierarchy(api_class("Meter2d", inherits: "Gauge"))
    assert_selection_error "conflicting lookup", "Meter2D", "Meter2d", api:
  end

  def test_missing_ancestor
    api = meter_hierarchy(api_class("Lost", inherits: "Absent"))
    assert_selection_error "missing ancestor", "Lost", api:
  end

  private

  def editor_meter
    api_class("EditorMeter", inherits: "Gauge", api_type: "editor")
  end

  def resolve(*names, api: meter_hierarchy)
    families = Spinel::FAMILIES
    with_registry(families, families.merge("batch" => names)) do
      Spinel::Selection.new(api, ["batch"], [])
    end
  end

  def assert_selection_error(message, *names, api: meter_hierarchy)
    error = assert_raises(ArgumentError) { resolve(*names, api:) }
    assert_includes error.message, message
  end
end
