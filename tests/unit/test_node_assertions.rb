require "minitest/autorun"
require_relative "../../lib/tests/node_assertions"
require_relative "../support/api_fixtures"

class NodeAssertionsTest < Minitest::Test
  include ApiFixtures

  def setup
    api = meter_hierarchy(api_class("Editor", inherits: "Node", api_type: "editor"))
    api.fetch("classes").find { it["name"] == "Node" }["inherits"] = "Object"
    @api = api
    @matrix = NodeAssertions.new(api)
  end

  def test_literal_calls_for_each_node
    source = @matrix.source
    %w[Node Gauge Meter2D].each do |name|
      assert_includes source, "Godot::#{name}.new"
      assert_includes source, "CHECKED #{name}"
    end
    refute_includes source, "Godot::Editor"
    refute_includes source, "send("
  end

  def test_generated_selectors
    assert_equal ["Gauge"], NodeAssertions.new(@api, node: "Gauge").nodes.map { it["name"] }
    assert_equal %w[Gauge Meter2D], NodeAssertions.new(@api, family: "Gauge").nodes.map { it["name"] }
    assert_raises(ArgumentError) { NodeAssertions.new(@api, node: "Editor") }
  end

  def test_omission_cannot_pass_by_count
    log = "CHECKED Node\nCHECKED Gauge\n"
    assert_raises(RuntimeError) { @matrix.verify(log) }
    assert_raises(RuntimeError) { @matrix.verify(log + "CHECKED Gauge\n") }
    assert_nil @matrix.verify(log + "CHECKED Meter2D\n")
  end
end
