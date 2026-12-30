require_relative "catalog"

module Spinel
  class RuntimeBindings
    attr_reader :api, :catalog

    def initialize(api)
      @api = api
      @catalog = Catalog.new(api)
    end

    def generate
      yield "build/bindings-skipped.txt", catalog.skipped.sort.join("\n") + "\n"
      yield "build/bindings.inc", native_table
      yield "build/bindings.rbs", signatures
      yield "build/spinel.rbs", signatures(pins: true)
      index = wrapper_index
      yield "build/wrappers.json", JSON.generate(index)
      yield "build/bindings.rb", Spinel.runtime_source(index, nil)
      # The bridge uses the GDExtension ABI directly for generated method binds.
      yield "build/profile.json", JSON.pretty_generate(Selection.new(api).native) + "\n"
      catalog.reserved_names
    end

    def coverage
      rows = catalog.nodes.map do |name|
        declared = catalog.classes[name]
        counts = %w[methods properties signals].map do |kind|
          entries = declared.fetch(kind, [])
          available = entries.count do |entry|
            key = entry["name"]
            catalog.members[name].key?(key) || catalog.members[name].key?("godot_#{key}")
          end
          "#{available}/#{entries.size}"
        end
        "#{name}  #{counts.join("  ")}"
      end
      summary = "Godot runtime API: Node and #{catalog.nodes.size - 1} descendants, #{catalog.nodes.count { catalog.constructible?(it) }} constructible including Node"
      [summary, [summary, "Bound/declared at the source class. Virtual callbacks are listed separately.",
                 "Class  Methods  Properties  Signals", *rows.sort, "", *catalog.skipped.sort].join("\n") + "\n"]
    end

    private

    def native_table
      lines = ["static const NativeClass runtime_classes[] = {", '{"", 0, false, ""},']
      catalog.ids.each_key do |name|
        parent = catalog.classes[name]["inherits"]
        lines << %Q[{"#{name}", #{catalog.ids.fetch(parent, 0)}, #{catalog.constructible?(name)}, "#{catalog.singletons[name]}"},]
      end
      lines.push("};", "static NativeMethod runtime_methods[] = {")
      catalog.ids.each do |name, id|
        catalog.members[name].values.sort_by { catalog.slots[it.name] }.each do |m|
          next if m.kind == :manual
          target = m.target
          spec = target.fetch("arguments", []).map { it["type"] }.join(";")
          kind = case m.kind
            when :signal then "SIGNAL_SLOT"
            when :read then "READ_SLOT"
            when :write then "WRITE_SLOT"
            else "METHOD_SLOT"
            end
          lines << %Q[{#{id}, #{catalog.slots.fetch(m.name)}, #{catalog.ids.fetch(m.owner)}, "#{target["name"]}", #{target.fetch("hash", 0)}u, "#{spec}", #{m.index || -1}, #{kind}, nullptr},]
        end
      end
      lines.push("};", "").join("\n")
    end

    def ruby_type(type)
      case type
      when "bool" then "bool"
      when "void", "BlockSignal" then type
      when "int", /\A(enum|bitfield)::/ then "Integer"
      when "float" then "Float"
      when "String", "StringName", "NodePath" then "String"
      when "Variant" then "untyped"
      when "Dictionary" then "Hash[untyped, untyped]"
      when "Array" then "Array[untyped]"
      when /\Atypedarray::(.+)/ then "Array[#{ruby_type($1)}]"
      when /\APacked(.+)Array\z/
        item = $1.sub(/^(?:Int\d+|Byte)$/, "int").sub(/^Float\d+$/, "float")
        "Array[#{ruby_type(item)}]"
      else
        return "#{type}?" if catalog.ids.key?(type)
        return type if catalog.values.key?(type) || %w[RID Callable Signal].include?(type)
        "untyped"
      end
    end

    public def signatures(pins: false)
      lines = ["module Godot"]
      unless pins
        lines.push("  class BlockSignal", "    def connect: () { (*untyped) -> untyped } -> BlockSignal", "  end")
        %w[RID Callable Signal].each { lines.push("  class #{it}", "  end") }
        catalog.values.each do |name, fields|
          lines.push("  class #{name}", "    def initialize: (#{fields.values.map { ruby_type(it) }.join(", ")}) -> void")
          fields.each { |key, type| lines << "    attr_accessor #{key}: #{ruby_type(type)}" }
          lines << "  end"
        end
      end
      catalog.ids.each_key do |name|
        base = catalog.classes[name]["inherits"]
        lines << "  class #{name}" + (base && !pins ? " < #{base}" : "")
        catalog.members[name].each_value do |m|
          result = ruby_type(m.result)
          next if pins && (m.static || !m.args.empty? || m.kind != :method || result != "Integer")
          args = m.args.map { |a| (a.key?("default_value") ? "?" : "") + ruby_type(a["type"]) }
          args << "*untyped" if m.kind == :vararg
          result = "Node" if name == "Node" && m.name == "get_node"
          lines << "    def #{m.static ? "self." : ""}#{m.name}: (#{args.join(", ")}) -> #{result}"
        end
        if !pins && name == "Node"
          lines.push("    def class_name: () -> String", "    def script_path: () -> String",
                     "    def spawn_scene: (String, String, Float, Float) -> Node",
                     "    def set_script: (String) -> void")
        elsif !pins && name == "RefCounted"
          lines << "    def release: () -> bool"
        end
        if name == "SceneTree" && !pins
          lines << "    def add_scene: (String, String) -> bool"
          lines.push("    def get_node: (String) -> Node", "    def get_node_or_null: (String) -> Node?")
        end
        lines << "  end"
      end
      unless pins
        lines.push("  module Variant", "  end")
        catalog.enums.each do |name, values|
          lines << "  module #{name}"
          values.each_key { lines << "    #{it}: Integer" }
          lines << "  end"
        end
      end
      lines.push("end", "").join("\n")
    end

    def wrapper_index
      classes = catalog.ids.to_h do |owner, id|
        methods = catalog.members[owner].values.filter_map do |m|
          next if m.kind == :manual
          [m.name, [catalog.slots[m.name], m.static, m.args.size, m.args.count { it.key?("default_value") }, m.kind.to_s]]
        end.to_h
        [owner, [id, catalog.classes[owner]["inherits"], methods]]
      end
      { "runtime" => classes, "enums" => catalog.enums, "values" => catalog.values }
    end
  end
end
