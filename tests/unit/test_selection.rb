require "minitest/autorun"
require_relative "../../src/bindings"
require_relative "../support/api_fixtures"

class SelectionTest < Minitest::Test
  include ApiFixtures

  def setup
    @api = meter_hierarchy(api_class("EditorMeter", inherits: "Gauge", api_type: "editor"))
  end

  def test_bridge_only_adds_dependencies_of_requested_headers
    assert_equal %w[Gauge Meter2D Node], Spinel::Selection.new(@api).native(["Meter2D"])["enabled_classes"]
  end

  def test_all_runtime_node_classes_are_selected
    catalog = Spinel::Catalog.new(@api)
    assert_equal %w[Node Gauge Meter2D], catalog.nodes
    assert_equal %w[Node Gauge Meter2D SceneTree], catalog.bases
    refute_includes catalog.classes, "EditorMeter"
  end

  def test_order_is_stable
    assert_equal Spinel::Catalog.new(@api).ids, Spinel::Catalog.new(@api.merge("classes" => @api["classes"].reverse)).ids
  end

  def test_missing_ancestor
    @api["classes"].delete_at(1)
    assert_raises(KeyError) { Spinel::Catalog.new(@api) }
  end

  def test_cyclic_inheritance
    @api["classes"][1]["inherits"] = "Gauge"
    assert_raises(ArgumentError) { Spinel::Catalog.new(@api) }
  end

  def test_reject_editor_headers
    assert_raises(ArgumentError) { Spinel::Selection.new(@api).native(["EditorMeter"]) }
  end
end
