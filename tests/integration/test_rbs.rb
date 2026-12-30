require "minitest/autorun"
require "rbs"
require_relative "../../lib/tests/node_assertions"
require "open3"
require "tmpdir"

class RBSTest < Minitest::Test
  SIGNATURES = "build/bindings.rbs"

  def test_generated_signatures_are_valid
    RBS::Parser.parse_signature(File.read(SIGNATURES))
    assert system("rbs", "-I", SIGNATURES, "validate")
  end

  def test_ruby_methods_match_signatures_and_defaults
    signatures = File.read(SIGNATURES).scan(/^  class (\w+)(?: < \w+)?\n(.*?)^  end$/m).to_h
    source = File.read("build/bindings.rb")
    assert system(RbConfig.ruby, "-c", "build/bindings.rb")
    assert_includes signatures.fetch("Node"), "def get_node_or_null: (String) -> Node?"
    assert_includes signatures.fetch("Node"), "def get_node: (String) -> Node"
    refute_includes signatures.fetch("Node"), "def get_node_2d:"
    compiled = {}
    owner = nil
    source.each_line do |line|
      if line =~ /^class (\w+)/
        owner = $1
        compiled[owner] ||= {}
      elsif line =~ /^def ([\w.=]+)\((.*)\)$/ && !$1.start_with?("self.wrap_")
        compiled[owner][$1] = $2
      end
    end
    runtime = JSON.load_file("build/wrappers.json").fetch("runtime")
    runtime.each do |klass, (_, _, methods)|
      declarations = signatures.fetch(klass).scan(/^    def ([\w.=]+): \((.*?)\)/).to_h
      methods.each do |name, (_, singleton, count, defaults, kind)|
        key = singleton ? "self.#{name}" : name
        args = declarations.fetch(key).gsub(/\[.*?\]/) { it.delete(",") }.split(", ")
        assert_equal defaults, args.count { it.start_with?("?") }, "#{klass}.#{key}"
        assert_equal count + (kind == "vararg" ? 1 : 0), args.size, "#{klass}.#{key}"
        next if klass == "SceneTree" && key == "quit"
        params = compiled.fetch(klass).fetch(key)
        expected = defaults > 0 || kind == "vararg" ? "*args" : Array.new(count) { "arg#{it}" }.join(", ")
        assert_equal expected, params, "#{klass}.#{key}"
      end
    end
  end

  def test_every_runtime_node_and_declared_member_has_a_binding
    nodes = NodeAssertions.new(JSON.load_file("build/extension_api.json")).nodes
    runtime = JSON.load_file("build/wrappers.json").fetch("runtime")
    bases = JSON.load_file("build/binding-names.json").fetch("reserved").keys
    assert_equal [*nodes.map { it.fetch("name") }, "SceneTree"].sort, bases.sort
    nodes.each do |node|
      name = node.fetch("name")
      _, parent, methods = runtime.fetch(name)
      assert_equal node.fetch("inherits"), parent
      node.fetch("methods", []).each do |method|
        next if method["is_virtual"]
        key = method.fetch("name")
        if name == "Node" && %w[get_node get_node_or_null set_process queue_free].include?(key)
          assert_includes File.read("src/game.rb"), "def #{key}"
        else
          slot = methods[key] || methods["godot_#{key}"]
          assert_includes %w[method vararg], slot&.last, "#{name}.#{key}"
        end
      end
      node.fetch("properties", []).each do |prop|
        key = prop.fetch("name")
        assert methods.key?(key), "#{name}.#{key}" unless prop["getter"].to_s.empty?
        assert methods.key?("#{key}="), "#{name}.#{key}=" unless prop["setter"].to_s.empty?
      end
      node.fetch("signals", []).each do |signal|
        key = signal.fetch("name")
        assert_equal "signal", (methods["#{key}_signal"] || methods[key])&.last, "#{name}.#{key}"
        assert_operator signal.fetch("arguments", []).size, :<=, 5
      end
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

  def test_required_lookup_rejects_non_node_return
    assert_rejected(SIGNATURES, <<~SOURCE)
      module Godot
        class Node
          def get_node(path)
            1
          end
        end
      end
      puts Godot::Node.new.get_node("x")
    SOURCE
  end

  private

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
