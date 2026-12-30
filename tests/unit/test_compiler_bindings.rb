require "minitest/autorun"
require_relative "../../src/generate"
require_relative "../../src/bindings"
require_relative "../support/registry"

class CompilerBindingsTest < Minitest::Test
  include Spinel
  include Registry

  def setup
    generator = BindingGenerator.new({}, Selection.new({ "classes" => [] }, [], []))
    generator.bindings = inherited_bindings
    generator.enums = {}
    with_registry(TYPES, TYPES.slice("int")) do
      generator.generate_ruby
      @index = generator.compiler_index
    end
    @full = (generator.ffi + generator.ruby).join("\n") + "\n"
  end

  def test_inherited_property_includes_all_matching_receivers_and_ffi
    ruby = compiler_bindings(@index, "node.value", "ready.connect")
    %w[base sibling].each do |owner|
      assert_includes ruby, "ffi_func :gs_#{owner}_read_value,"
      assert_includes ruby, "Godot.gs_#{owner}_read_value("
    end
    assert_includes ruby, "class Child < Base"
    assert_includes ruby, "def ready"
    refute_includes ruby, "other"
  end

  def test_direct_ffi_and_property_removal
    ruby = compiler_bindings(@index, "Godot.gs_child_other(1)", "")
    assert_includes ruby, "ffi_func :gs_child_other,"
    refute_includes ruby, "read_value"
    refute_includes ruby, "def ready"
  end

  def test_dynamic_lookup_preserves_every_wrapper_in_order
    assert_equal @full, compiler_bindings(@index, "node.public_send(name)", "")
  end

  private

  def inherited_bindings
    {
      "Base" => class_binding("Base", "read_value"),
      "Child" => class_binding("Child", "other", parent: "Base",
                               properties: { "value" => ["read_value", nil] }, signals: { "ready" => 0 }),
      "Sibling" => class_binding("Sibling", "read_value"),
    }
  end

  def class_binding(owner, name, parent: nil, properties: {}, signals: {})
    method = MethodBinding.new(owner, name, Signature.new([], "int"), false)
    ClassBinding.new(parent, false, [method], properties, signals)
  end
end
