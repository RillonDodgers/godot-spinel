require "minitest/autorun"
require_relative "../../src/generate"

class CompilerBindingsTest < Minitest::Test
  def setup
    @index = {
      "runtime" => {
        "Node" => [1, nil, { "name" => [1, false, 0, 0, "property"] }],
        "Base" => [2, "Node", { "value" => [2, false, 0, 0, "property"] }],
        "Child" => [3, "Base", { "start" => [3, false, 2, 1, "method"] }],
        "Sibling" => [4, "Node", { "value" => [2, false, 0, 0, "property"] }],
      },
      "values" => {},
      "enums" => { "Child::Mode" => { "ON" => 1 } },
    }
  end

  def test_inherited_property_includes_all_matching_receivers
    ruby = Spinel.compiler_bindings(@index, "node.value", "node.name")
    assert_equal 2, ruby.scan("def value(").size
    assert_includes ruby, "class Child < Base"
    assert_includes ruby, "def name("
    refute_includes ruby, "def start("
    refute_includes ruby, "module Mode"
  end

  def test_factory_includes_unmentioned_return_types
    source = Spinel.compiler_bindings(@index, "", "")
    assert_includes source, "when 3 then Godot::Child.new(id)"
    refute_includes source, "Godot.construct(3)"
  end

  def test_defaults_and_construction
    source = Spinel.compiler_bindings(@index, "Godot::Child.new.start(Godot::Child::Mode::ON)", "")
    assert_includes source, "def start(*args)"
    assert_includes source, "Godot.construct(3)"
    assert_includes source, "ON = 1"
  end

  def test_ancestor_script_has_only_missing_forwarders
    script = Spinel::Script.new("shared.rb", "Shared", "Base", [], [])
    ruby = Spinel.compiler_bindings(@index, "start(1); value", "", [script])
    mixin = ruby.split("module SpinelForShared").last
    assert_includes mixin, "include SpinelForShared"
    assert_includes mixin, "def start(*args)"
    refute_includes mixin, "def value"
    refute_includes ruby, "method_missing"
  end
end
