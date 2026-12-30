require "minitest/autorun"
require "rbs"
require "open3"
require "tmpdir"

class RBSTest < Minitest::Test
  SIGNATURES = "build/bindings.rbs"

  def test_generated_signatures_are_valid
    RBS::Parser.parse_signature(File.read(SIGNATURES))
    assert system("rbs", "-I", SIGNATURES, "validate")
  end

  def test_ruby_methods_match_signatures_and_defaults
    rbs = File.read(SIGNATURES)
    ruby = File.read("build/bindings.rb")
    rbs.scan(/^  class (\w+)( < \w+)?\n(.*?)^  end$/m) do |klass, parent, body|
      next if klass == "BlockSignal"
      source = ruby[/^  class #{klass}#{parent}\n(.*?)^  end$/m, 1]
      refute_nil source, klass
      assert_matching_methods(klass, source, body)
    end
  end

  def test_compiler_accepts_inherited_integer_return
    assert_compiles("build/spinel.rbs", inherited_return("7"))
  end

  def test_compiler_rejects_inherited_string_return
    assert_rejected("build/spinel.rbs", inherited_return('"bad"'))
  end

  def test_compiler_checks_block_return_types
    # Spinel checks block returns but drops an unknown class.
    assert_rejected(SIGNATURES, <<~SOURCE)
      module Godot
        class BlockSignal
          def connect(&block)
            1
          end
        end
      end
      puts Godot::BlockSignal.new.connect { 1 }
    SOURCE
  end

  def test_typed_lookup_ignores_an_unknown_result_class
    assert_compiles(SIGNATURES, label_lookup)
  end

  def test_typed_lookup_checks_a_known_result_class
    assert_rejected(SIGNATURES, "module Godot; class Label; end; end\n" + label_lookup)
  end

  private

  def assert_matching_methods(klass, source, body)
    methods = source.scan(/^    def ([\w.=]+)(?:\((.*?)\))?$/).to_h
    body.scan(/^    def ([\w.=]+): \((.*?)\)/) do |name, args|
      assert methods.key?(name), "#{klass}##{name}"
      params = methods.delete(name).to_s
      assert_equal params.split(", ").size, args.split(", ").size, name
      assert_equal params.empty?, args.empty?, name
      assert_equal params.scan(" = ").size, args.split(", ").count { it.start_with?("?") }, name
    end
    assert_empty methods.keys - %w[__bind __native_id], klass
  end

  def inherited_return(value)
    <<~SOURCE
      module Godot
        class CanvasItem
          def get_z_index
            #{value}
          end
        end
      end
      puts Godot::CanvasItem.new.get_z_index
    SOURCE
  end

  def label_lookup
    <<~SOURCE
      module Godot
        class Node
          def get_label(path)
            1
          end
        end
      end
      puts Godot::Node.new.get_label("x")
    SOURCE
  end

  def assert_compiles(signatures, body)
    _, error, status = compile(signatures, body)
    assert status.success?, error
  end

  def assert_rejected(signatures, body)
    _, error, status = compile(signatures, body)
    refute status.success?, body
    assert_includes error, "seed contradicted"
  end

  def compile(signatures, body)
    Dir.mktmpdir do |directory|
      source = File.join(directory, "example.rb")
      File.write(source, body)
      Open3.capture3("spinel", source, "--rbs", signatures, "--strict-rbs",
                     "-c", "-o", File.join(directory, "example.c"))
    end
  end
end
