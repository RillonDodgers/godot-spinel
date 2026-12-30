module Spinel
  extend self
  # Shared with the editor's ECMAScript regex. Keep capture groups stable.
  DECLARATION = <<~'PATTERN'.chomp
    \s*export\s+:([a-z][a-z0-9_]*)\s*,\s*default:\s*(true|false|-?(?:0|[1-9][0-9]*)(?:\.[0-9]+(?:[eE][+-]?[0-9]+)?)?|"[^"\\]*"|'[^'\\]*')\s*(?:#.*)?
  PATTERN

  Export = Data.define(:name, :kind, :default) do
    def declaration
      "export :#{name}, default: #{default}"
    end

    def accessors(script, slot)
      args = "@native_id || Godot.gs_current_id, #{script}, #{slot}"
      comparison = kind == "bool" ? " != 0" : ""
      value = kind == "bool" ? "(value ? 1 : 0)" : "value"
      ["  def #{name}", "    Godot.gs_export_#{kind}(#{args})#{comparison}", "  end",
       "  def #{name}=(value)", "    Godot.gs_set_export_#{kind}(#{args}, #{value})", "  end"]
    end
  end

  def literal_kind(value)
    case value
    when "true", "false" then return "bool"
    when /\A['"]/ then return "string" unless value.include?('#{')
    when /\./ then return "float" if value.to_f.finite?
    else return "int" if (-(2 ** 63)...2 ** 63).cover?(value.to_i)
    end
    raise ArgumentError, "expected a literal float, integer, boolean or plain quoted string"
  end

  def parse_exports(source, path, reserved)
    used = Set.new(reserved).merge(source.scan(/^\s*def\s+([a-z_]\w*)/).flatten)
    source.each_line(chomp: true).with_index(1).filter_map do |line, number|
      next unless line.match?(/^\s*export\b/)
      match = /\A#{DECLARATION}\z/o.match(line)
      raise ArgumentError, "expected export :name, default: literal" unless match
      name, value = match.captures
      raise ArgumentError, "duplicate or reserved export '#{name}'" unless used.add?(name)
      Export.new(name, literal_kind(value), value)
    rescue ArgumentError => error
      raise ArgumentError, "#{path}:#{number}: #{error}"
    end
  end
end
