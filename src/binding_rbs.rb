module Spinel
  module BindingRBS
    extend self
    SCALARS = { "int" => "Integer", "float" => "Float", "bool" => "bool", "String" => "String", "StringName" => "String", "void" => "void" }

    def declaration(name, arguments, result, optional = 0)
      required = arguments.length - optional
      args = arguments.map.with_index { |arg, i| i >= required ? "?#{arg}" : arg }
      "    def #{name}: (#{args.join(", ")}) -> #{result}"
    end

    def render(bindings, types, lookups, references, enums, pins: false)
      ruby_type = lambda do |kind|
        next kind + "?" if references.include?(kind)
        next "Integer" if kind.start_with?("enum::", "bitfield::")
        SCALARS.fetch(kind, kind)
      end
      lines = ["module Godot"]
      unless pins
        lines.push("  class BlockSignal", "    def connect: () { (*untyped) -> untyped } -> BlockSignal", "  end")
        types.each_value do |conv|
          next if conv.fields.empty?
          kind = ruby_type.call(conv.component)
          lines.push("  class #{conv.native}", declaration("initialize", [kind] * conv.fields.size, "void"))
          conv.fields.each { |field| lines.push(declaration(field, [], kind), declaration(field + "=", [kind], kind)) }
          lines << "  end"
        end
      end
      signatures = {}
      bindings.each do |owner, binding|
        methods = signatures[owner] = signatures.fetch(binding.parent, {}).dup
        prefix = binding.singleton ? "self." : ""
        body = []
        binding.methods.each do |method|
          sig = methods[method.name] = method.signature
          args = sig.arguments.map(&ruby_type)
          result = ruby_type.call(sig.result)
          # Pin only tested integer instance getters.
          next if pins && (binding.singleton || args.any? || result != "Integer")
          body << declaration(prefix + method.name, args, result, sig.defaults.size)
        end
        unless pins
          binding.properties.each do |key, (getter, setter)|
            kind = ruby_type.call(methods.fetch(getter).result)
            body << declaration(prefix + key, [], kind) if key != getter
            body << declaration(prefix + key + "=", [kind], "void") if setter
          end
          binding.signals.each_key { body << declaration(it, [], "BlockSignal") }
          if %w[Node SceneTree].include?(owner)
            lookups.each do |target, name|
              body << declaration(name, ["String"], target + "?") if bindings[target] && !bindings[target].singleton
            end
          end
        end
        parent = binding.parent && !pins ? " < #{binding.parent}" : ""
        lines.push("  class #{owner}#{parent}", *body, "  end") unless pins && body.empty?
      end
      unless pins
        scopes = enums.keys.filter_map { it.split(".").first if it.include?(".") }
        (scopes.uniq - bindings.keys).sort.each { lines.push("  class #{it}", "  end") }
        enums.each do |name, values|
          lines << "  module " + name.gsub(".", "::")
          values.each { lines << "    #{it["name"]}: Integer" }
          lines << "  end"
        end
      end
      lines.push("end", "").join("\n")
    end
  end
end
