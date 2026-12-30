require "json"

# Derive the inventory independently of the SDK's ancestry walk and slot table.
# Generate Ruby source before invoking Spinel. Nothing is discovered at runtime.
class NodeAssertions
  attr_reader :nodes

  def initialize(api)
    core = api.fetch("classes").select { it.fetch("api_type") == "core" }
    children = core.group_by { it["inherits"] }
    @nodes = [core.find { it.fetch("name") == "Node" } || raise("Node missing")]
    @nodes.each { |node| @nodes.concat(children.fetch(node["name"], [])) }
  end

  def source
    batches = nodes.each_slice(16).to_a
    lines = ["class AllNodes < Godot::SceneTree", "  def _initialize"]
    batches.each_index { lines << "    batch_#{it}" }
    lines.push(%Q[    puts "PASS: #{nodes.size} runtime node classes"], "    quit(0)", "  end")
    batches.each_with_index do |batch, i|
      lines << "  def batch_#{i}"
      batch.each { |node| lines.concat(assertions(node)) }
      lines << "  end"
    end
    lines.push("end", "").join("\n")
  end

  private

  def assertions(node)
    name = node.fetch("name")
    # Godot logs a native error on every notification when XR is disabled.
    if name == "OpenXRRenderModelManager"
      return ['    if Godot::Engine.has_singleton("OpenXRRenderModelExtension")',
              '      manager = Godot::OpenXRRenderModelManager.new',
              '      raise "XR manager" unless manager.is_a?(Godot::Node)',
              '      manager.queue_free', '    else', '      puts "SKIP: OpenXRRenderModelManager requires XR"', '    end']
    end
    if node.fetch("is_instantiable")
      [
        "    node_#{name} = Godot::#{name}.new",
        %Q[    raise "#{name} identity" unless node_#{name}.class_name == "#{name}" && node_#{name}.get_node(".").equal?(node_#{name})],
        %Q[    raise "#{name} inheritance" unless node_#{name}.is_a?(Godot::#{node.fetch("inherits")})],
        "    node_#{name}.queue_free",
      ]
    else
      ["    begin", "      Godot::#{name}.new", %Q[      raise "#{name} should be abstract"], "    rescue TypeError", "      nil", "    end"]
    end
  end
end
