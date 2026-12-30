require "rbs"
require "open3"
require "tmpdir"

def probe(directory, signatures, body, rejected)
  source = File.join(directory, "example.rb")
  File.write(source, body)
  _, error, status = Open3.capture3("spinel", source, "--rbs", signatures, "--strict-rbs", "-c", "-o", File.join(directory, "example.c"))
  valid = rejected ? !status.success? && error.include?("seed contradicted") : status.success?
  raise error unless valid
end

signatures = "build/bindings.rbs"
rbs = File.read(signatures)
RBS::Parser.parse_signature(rbs)
system("rbs", "-I", signatures, "validate", exception: true)
ruby = File.read("build/bindings.rb")
rbs.scan(/^  class (\w+)( < \w+)?\n(.*?)^  end$/m) do |klass, parent, body|
  next if klass == "BlockSignal"
  source = ruby[/^  class #{klass}#{parent}\n(.*?)^  end$/m, 1] or raise klass
  methods = source.scan(/^    def ([\w.=]+)(?:\((.*?)\))?$/).to_h
  body.scan(/^    def ([\w.=]+): \((.*?)\)/) do |name, args|
    params = methods.delete(name) { raise name }.to_s
    raise name unless params.split(", ").size == args.split(", ").size && params.empty? == args.empty?
    raise name unless params.scan(" = ").size == args.split(", ").count { it.start_with?("?") }
  end
  raise methods.inspect unless (methods.keys - %w[__bind __native_id]).empty?
end

Dir.mktmpdir do |directory|
  ["7", '"bad"'].each do |value|
    probe(directory, "build/spinel.rbs", <<~SOURCE, value != "7")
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
  # Spinel checks block returns but drops an unknown class.
  probe(directory, signatures, <<~SOURCE, true)
    module Godot
      class BlockSignal
        def connect(&block)
          1
        end
      end
    end
    puts Godot::BlockSignal.new.connect { 1 }
  SOURCE
  lookup = <<~SOURCE
    module Godot
      class Node
        def get_label(path)
          1
        end
      end
    end
    puts Godot::Node.new.get_label("x")
  SOURCE
  probe(directory, signatures, lookup, false)
  probe(directory, signatures, "module Godot; class Label; end; end\n" + lookup, true)
end
puts "PASS: generated RBS, inheritance, arities, defaults and Spinel pin probes"
