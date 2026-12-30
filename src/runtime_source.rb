module Spinel
  def runtime_source(index, names, scripts = [])
    RuntimeSource.new(index, names, scripts).render
  end

  # The SDK emits explicit calls for the names in the project. A Ruby
  # override can reach the same slot via super on a broader script base.
  class RuntimeSource
    def initialize(index, names, scripts)
      @classes, @enums, @values = index.values_at("runtime", "enums", "values")
      @names, @scripts = names, scripts
      @lines = ["module Godot"]
    end

    def render
      values
      math_conversions
      @classes.each do |owner, (id, parent, methods)|
        @lines << "class #{owner}" + (parent ? " < #{parent}" : "")
        # Only named classes need a zero-argument constructor. All
        # concrete return paths share the same inherited wrapping path.
        if owner != "SceneTree" && (owner == "Object" || used?(owner))
          @lines << "def initialize(id = 0)\n__bind(id == 0 ? Godot.construct(#{id}) : id)\nGodot.binding_register(__native_id, self, 0)\nend"
        end
        methods.each do |name, data|
          next unless used?(name)
          next if owner == "SceneTree" && name == "quit"
          method(name, data, id)
        end
        @lines << "end"
      end
      factory
      enums
      @lines << "end"
      @scripts.each { forwarders(it) }
      @lines.join("\n") + "\n"
    end

    private

    def used?(name)
      !@names || @names.include?(name.delete_suffix("="))
    end

    def values
      @values.each do |name, fields|
        @lines << "class #{name}" << "def initialize(#{fields.keys.join(", ")})"
        fields.each do |key, type|
          @lines << "@#{key} = #{component(type, key)}"
        end
        @lines << "end"
        fields.each do |key, type|
          @lines.push("def #{key}", "@#{key}", "end", "def #{key}=(value)", "@#{key} = #{component(type, "value")}", "end")
        end
        @lines << "end"
      end
    end

    def math_conversions
      @lines << "def self.push_math(value)"
      @values.each_with_index do |(name, fields), i|
        @lines << "if value.is_a?(Godot::#{name})"
        fields.each_key { @lines << "Godot.push_variant(value.#{it}, 0)" }
        @lines << %Q[raise TypeError, "Invalid #{name}" if Godot.gs_compose(#{i+5}, #{fields.size}) == 0]
        @lines << "return" << "end"
      end
      @lines << 'raise TypeError, "Unsupported Godot value"' << "end"
      @lines << "def self.read_math(type, depth)" << "case type"
      @values.each_with_index do |(name, fields), i|
        args = Array.new(fields.size) { "Godot.part(#{it}, depth)" }
        @lines << "when #{i+5} then Godot::#{name}.new(#{args.join(", ")})"
      end
      @lines << "end" << "end"
    end

    def component(type, value)
      return "#{value}.to_i" if type == "int"
      return "#{value}.to_f" if type == "float"
      fields = @values.fetch(type).keys.map { "#{value}.#{it}" }
      "Godot::#{type}.new(#{fields.join(", ")})"
    end

    def enums
      @enums.each do |path, constants|
        scope, _, name = path.rpartition("::")
        next unless used?(name) || constants.keys.any? { used?(it) }
        @lines << (scope == "Variant" ? "module Variant" : "class #{scope}") unless scope.empty?
        @lines << "module #{name}"
        constants.each { |k, v| @lines << "#{k} = #{v}" }
        @lines << "end"
        @lines << "end" unless scope.empty?
      end
    end

    def factory
      groups = @classes.each_slice(48).to_a
      groups.each_with_index do |group, i|
        @lines << "def self.wrap_#{i}(type, id)" << "case type"
        group.each { |k, (type, _)| @lines << "when #{type} then Godot::#{k}.new(id)" }
        @lines << "end" << "end"
      end
      @lines << "def self.resolve(id)" << "return nil if id == 0" << "known = Godot.binding_get(id)" << "return known if known"
      @lines << "type = Godot.gs_type(id)"
      groups.each_with_index do |group, i|
        @lines << "return Godot.wrap_#{i}(type, id) if type <= #{group.last.last.first}"
      end
      @lines << "nil" << "end"
    end

    def method(name, data, id)
      slot, static, count, defaults, kind = data
      rest = defaults.positive? || kind == "vararg"
      args = rest ? "*args" : Array.new(count) { "arg#{it}" }.join(", ")
      receiver = static ? "0, #{slot}, #{id}" : "__native_id, #{slot}, 0"
      @lines << "def #{static ? "self." : ""}#{name}(#{args})"
      @lines << "Godot.invoke(#{receiver}, #{rest ? "args" : "[#{args}]"})"
      @lines << "end"
    end

    def forwarders(script)
      return if script.base == "SceneTree"
      inherited = Set.new
      type = script.base
      while type
        _, type, methods = @classes.fetch(type)
        inherited.merge(methods.keys)
      end
      extra = {}
      @classes.each_value do |_, parent, methods|
        while parent && parent != script.base
          parent = @classes.fetch(parent)[1]
        end
        next unless parent
        methods.each do |name, data|
          next unless used?(name) && !data[1] && !inherited.include?(name)
          extra[name] = data
        end
      end
      return if extra.empty?
      mixin = "SpinelFor#{script.name}"
      @lines << "module #{mixin}"
      extra.each do |name, data|
        slot = data.first
        method(name, [slot, false, 1, 0, name.end_with?("=") ? "property" : "vararg"], 0)
      end
      @lines << "end" << "class #{script.name} < Godot::#{script.base}" << "include #{mixin}" << "end"
    end
  end
end
