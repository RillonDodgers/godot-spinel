require "minitest/autorun"
require_relative "../../src/api_coverage"
require_relative "../support/api_fixtures"

class BindingsTest < Minitest::Test
  include ApiFixtures

  def setup
    @api = meter_hierarchy(
      api_class("Resource", is_refcounted: true),
      api_class("Service", methods: [api_method("start")]),
      gauge_methods: [
        api_method("get_value", ["int"], "float", hash: 291),
        api_method("set_value", ["int", "float"]),
        api_method("set_mode", ["enum::Gauge.Mode", "StringName"], default: '"blue"'),
        api_method("set_flags", ["bitfield::Gauge.Mask"]),
        api_method("friends", [], "typedarray::Node"),
        api_method("points", ["PackedVector2Array"], "Dictionary"),
        api_method("target", ["Node"], "Node", default: "null"),
        api_method("attach", ["Resource"], "Resource"),
        api_method("emit", ["StringName"], "int", is_vararg: true),
        api_method("begin"),
        api_method("_draw", is_virtual: true),
        api_method("native", ["void*"]),
      ]
    )
    @api["builtin_classes"] << { "name" => "Vector2", "members" => [{ "name" => "x", "type" => "float" }] }
    @api["singletons"] << { "type" => "Service", "name" => "Service" }
    gauge = @api["classes"].find { it["name"] == "Gauge" }
    gauge["is_instantiable"] = false
    gauge["enums"] = [{ "name" => "Mode", "values" => [{ "name" => "ON", "value" => 1 }] }]
    gauge["signals"] = [{ "name" => "points", "arguments" => [{ "type" => "int" }, { "type" => "Node" }] }]
    @api["classes"].find { it["name"] == "Meter2D" }["properties"] = [
      { "name" => "readout", "getter" => "get_value", "setter" => "set_value", "index" => 2 },
      { "name" => "readonly", "getter" => "_private", "type" => "int" },
    ]
    @generator = Spinel::RuntimeBindings.new(@api)
    @catalog = @generator.catalog
    @gauge = @catalog.members["Gauge"]
    @meter = @catalog.members["Meter2D"]
  end

  def test_construction
    assert @catalog.constructible?("Meter2D")
    assert @catalog.constructible?("Resource")
    refute @catalog.constructible?("Gauge")
    refute @catalog.constructible?("Service")
    refute @catalog.constructible?("Modes")
  end

  def test_indexed_inherited_property
    assert_equal 291, @meter["readout"].target["hash"]
    assert_equal "Gauge", @meter["readout"].owner
    assert_equal 2, @meter["readout="].index
    assert_empty @meter["readout"].args
    assert_equal ["float"], @meter["readout="].args.map { it["type"] }
  end

  def test_private_getter
    assert_equal :read, @meter.fetch("readonly").kind
    refute @meter.key?("readonly=")
  end

  def test_name_collisions
    assert_equal :method, @gauge.fetch("godot_begin").kind
    assert_equal :method, @gauge.fetch("points").kind
    assert_equal :signal, @gauge.fetch("points_signal").kind
    assert_equal 2, @gauge["points_signal"].target["arguments"].size
  end

  def test_exclusions_are_recorded
    assert_equal ["Gauge._draw (method): virtual callback", "Gauge.native (method): native pointer"], @catalog.skipped
    refute @gauge.key?("_draw")
    refute @gauge.key?("native")
  end

  def test_enums_and_flags
    assert_equal({ "ON" => 1 }, @catalog.enums["Gauge::Mode"])
    assert_includes signatures, "def set_flags: (Integer) -> void"
    assert_includes signatures, "def set_mode: (Integer, ?String) -> void"
  end

  def test_arrays_and_dictionary
    assert_includes signatures, "def friends: () -> Array[Node?]"
    assert_includes signatures, "def points: (Array[Vector2]) -> Hash[untyped, untyped]"
  end

  def test_nullable_objects
    assert_includes signatures, "def target: (?Node?) -> Node?"
    assert_includes signatures, "def attach: (Resource?) -> Resource?"
  end

  def test_singleton_and_variadic_signatures
    assert_includes signatures, "def self.start: () -> void"
    assert_includes signatures, "def emit: (String, *untyped) -> Integer"
  end

  def test_reserves_inherited_api_for_exports
    names = @catalog.reserved_names["Meter2D"]
    %w[get_node get_node_or_null get_value set_flags readout points_signal].each { assert_includes names, it }
    refute_includes names, "get_meter_2d"
  end

  def test_malformed_schema
    @api.delete("global_enums")
    assert_raises(KeyError) { Spinel::Catalog.new(@api) }
  end

  def test_coverage
    summary, report = Spinel.coverage(@api)
    assert_includes summary, "Node and 2 descendants"
    assert_includes report, "Meter2D  0/0  2/2  0/0"
  end

  private

  def signatures
    @generator.signatures
  end
end
