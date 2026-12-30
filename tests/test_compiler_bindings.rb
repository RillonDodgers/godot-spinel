require "minitest/autorun"
require_relative "../src/generate"
require_relative "../src/bindings"

class CompilerBindingsTest < Minitest::Test
  include Spinel

  def wrapper(owner, name)
    MethodBinding.new(owner, name, Signature.new([], "int"), false)
  end

  def setup
    generator = BindingGenerator.new({}, Selection.new({ "classes" => [] }, [], []))
    generator.bindings = {
      "Base" => ClassBinding.new(nil, false, [wrapper("Base", "read_value")], {}, {}),
      "Child" => ClassBinding.new("Base", false, [wrapper("Child", "other")], { "value" => ["read_value", nil] }, { "ready" => 0 }),
      "Sibling" => ClassBinding.new(nil, false, [wrapper("Sibling", "read_value")], {}, {}),
    }
    generator.enums = {}
    types = TYPES.dup
    TYPES.replace(types.slice("int"))
    generator.generate_ruby
    @index = generator.compiler_index
    @full = (generator.ffi + generator.ruby).join("\n") + "\n"
  ensure
    TYPES.replace(types) if types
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
end
