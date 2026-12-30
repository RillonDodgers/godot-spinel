require "json"
require "open3"
require_relative "binding_rbs"
require_relative "selection"

module Spinel
  CHILD_LOOKUPS = DEMO_LOOKUPS.to_h { [it, lookup(it)] }
  RESERVED = %w[
    alias and begin break case class def defined do else elsif end ensure false for if
    in module next nil not or redo rescue retry return self super then true undef
    unless until when while yield initialize clone dup inspect send method methods
    object_id hash freeze display extend public_send raise puts print require to_s
    text script_path class_name set_process set_script get_node add_scene quit queue_free spawn_scene
  ].to_set.merge(CHILD_LOOKUPS.values)

  Conversion = Struct.new(:native, :abi, :fallback, :fields, :buffer, :ffi, :component) do
    def initialize(native, abi, fallback, fields = [], buffer = nil, ffi: nil, component: "float")
      super(native, abi, fallback, fields, buffer, ffi, component)
    end

    def components
      component == "Vector2" ? fields.product(%w[x y]).map { it.join(".") } : fields
    end

    def cpp_components
      return [0, 1, 2].product(%w[x y]).map { |i, axis| "value[#{i}].#{axis}" } if native == "Transform2D"
      components.map { "value.#{it}" }
    end

    def ruby_arg(name)
      native == "bool" ? "(#{name} ? 1 : 0)" : name
    end

    def cpp_arg(name)
      return "static_cast<#{native}>(#{name})" if ffi == "int64" && native != "int64_t"
      return "#{native}(String::utf8(#{name}))" if ffi == "str"
      name
    end
  end

  BORROWED = %w[Node Control]
  REFERENCES = BORROWED + RETAINED
  TYPES = REFERENCES.to_h { [it, Conversion.new(it, "uint64_t", "0", ffi: "uint64")] }.merge(
    "bool" => Conversion.new("bool", "int", "0"),
    "int" => Conversion.new("int64_t", "int64_t", "0", ffi: "int64"),
    "String" => Conversion.new("String", "const char *", '""', ffi: "str"),
    "StringName" => Conversion.new("StringName", "const char *", '""', ffi: "str"),
    "Rect2" => Conversion.new("Rect2", "double", "Rect2()", ["position", "size"], "rect_out", component: "Vector2"),
    "Transform2D" => Conversion.new("Transform2D", "double", "Transform2D()", ["x", "y", "origin"], "transform_out",
                                    component: "Vector2"),
    "Vector2i" => Conversion.new("Vector2i", "double", "Vector2i()", ["x", "y"], "v2i_out", component: "int"),
    "Vector3" => Conversion.new("Vector3", "double", "Vector3()", ["x", "y", "z"], "v3_out"),
    "Color" => Conversion.new("Color", "double", "Color()", ["r", "g", "b", "a"], "color_out"),
    "float" => Conversion.new("double", "double", "0.0"),
    "Vector2" => Conversion.new("Vector2", "double", "Vector2()", ["x", "y"], "vector_out"),
  )
  NAMED = ["enum::", "bitfield::"]
  INT64 = (-(1 << 63)...(1 << 63))

  def named_types(api)
    groups = [["", api.fetch("global_enums", [])]]
    api.fetch("classes").each { groups << [it.fetch("name") + ".", it.fetch("enums", [])] }
    result = {}
    groups.each do |prefix, enums|
      enums.each do |enum|
        name = prefix + enum.fetch("name")
        values = enum.fetch("values")
        raise ArgumentError, "#{name} exceeds signed 64-bit ABI" unless values.all? { INT64.cover?(it.fetch("value")) }
        result[(enum["is_bitfield"] ? NAMED.last : NAMED.first) + name] = values
      end
    end
    result
  end

  def conversion(kind)
    return TYPES.fetch(kind) unless kind.start_with?(*NAMED)
    name = kind.split("::").last.gsub(".", "::")
    native = kind.start_with?("bitfield::") ? "BitField<#{name}>" : name
    Conversion.new(native, "int64_t", "0", ffi: "int64")
  end

  Signature = Struct.new(:arguments, :result, :defaults) do
    def initialize(arguments, result, defaults = [])
      super(arguments, result, defaults)
    end
  end
  ClassBinding = Struct.new(:parent, :singleton, :methods, :properties, :signals)

  def literal_default(kind, value)
    return value == "null" if REFERENCES.include?(kind)
    return value == '&""' if kind == "StringName"
    return %w[true false].include?(value) if kind == "bool"
    if kind == "int" || kind.start_with?(*NAMED)
      return value.match?(/\A-?(0|[1-9][0-9]*)\z/) && INT64.cover?(value.to_i)
    end
    kind == "float" && value.match?(/\A-?[0-9]+(?:[.][0-9]+)?(?:[eE][+-]?[0-9]+)?\z/)
  end

  def index(items)
    items.to_h { [it.fetch("name"), it] }
  end

  def name_error(name, lookups = [])
    return "non-public or invalid name" unless name.match?(/\A[a-z][a-z0-9_]*\z/)
    "reserved Ruby or helper name" if RESERVED.include?(name) || lookups.include?(name)
  end

  def method_error(method, signature, enums)
    %w[is_static is_virtual is_vararg].each { return it.delete_prefix("is_") if method[it] }
    optional = false
    method.fetch("arguments", []).each do |arg|
      kind = arg.fetch("type")
      if arg.key?("default_value")
        optional = true
        return "default argument #{arg["name"]}" unless literal_default(kind, arg["default_value"])
      elsif optional
        return "required argument after default"
      end
      return "unsupported argument #{arg["name"]} (#{kind})" unless TYPES.key?(kind) || enums.include?(kind)
    end
    result = signature.result
    "unsupported return #{result}" unless result == "void" || TYPES.key?(result) || enums.include?(result)
  end

  def property_error(prop, methods)
    kind = prop.fetch("type")
    return "indexed property" if prop.key?("index")
    return "unsupported type #{kind}" unless TYPES.key?(kind)
    getter, setter = prop.values_at("getter", "setter")
    read = methods[getter]
    kind = read.result if kind == "int" && read&.result&.start_with?(*NAMED)
    return "missing or incompatible getter #{getter || "None"}" unless read == Signature.new([], kind)
    return "missing or incompatible setter #{setter}" if setter && !setter.empty? && methods[setter] != Signature.new([kind], "void")
    "name conflicts with method" if methods.key?(prop["name"]) && prop["name"] != getter
  end

  def discover(cls, enums = {}, classes: nil, enabled: nil, lookups: [])
    methods, properties, skipped = {}, {}, []
    declared = cls.fetch("methods", [])
    declared.sort_by { it.fetch("name") }.each do |method|
      name = method.fetch("name")
      args = method.fetch("arguments", [])
      sig = Signature.new(args.map { it.fetch("type") }, method.fetch("return_value", { "type" => "void" }).fetch("type"), args.filter_map { it["default_value"] })
      reason = name_error(name, lookups) || method_error(method, sig, enums)
      reason = "duplicate method" if methods.key?(name)
      if reason
        skipped << "#{cls["name"]}.#{name} (method): #{reason}"
      else
        methods[name] = sig
      end
    end

    accessors = methods.dup
    seen = declared.map { it["name"] }.to_set
    parent = cls["inherits"]
    while (ancestor = classes&.[](parent))
      if !enabled || enabled.include?(parent)
        inherited = discover(ancestor, enums, lookups:).first
        inherited.each { |name, sig| accessors[name] = sig unless seen.include?(name) }
      end
      seen.merge(ancestor.fetch("methods", []).map { it["name"] })
      parent = ancestor["inherits"]
    end
    cls.fetch("properties", []).sort_by { it.fetch("name") }.each do |prop|
      name = prop.fetch("name")
      reason = name_error(name, lookups) || property_error(prop, accessors)
      reason = "duplicate property" if properties.key?(name)
      if reason
        skipped << "#{cls["name"]}.#{name} (property): #{reason}"
      else
        properties[name] = prop.values_at("getter", "setter")
      end
    end
    [methods, properties, skipped]
  end

  def discover_signals(cls, methods, properties, lookups = [])
    signals, skipped = {}, []
    cls.fetch("signals", []).sort_by { it.fetch("name") }.each do |signal|
      name = signal.fetch("name")
      args = signal.fetch("arguments", []).map { it.fetch("type") }
      reason = name_error(name, lookups)
      if [methods, properties, signals].any? { it.key?(name) }
        reason = "name conflicts with another member"
      elsif ![[], ["Node2D"], ["Area2D"]].include?(args)
        reason = "unsupported signal arguments " + args.join(", ")
      end
      if reason
        skipped << "#{cls["name"]}.#{name} (signal): #{reason}"
      else
        signals[name] = args.length
      end
    end
    [signals, skipped]
  end

  def singleton_exclusions(owner, signals)
    signals.keys.map { "#{owner}.#{it} (signal): singleton has no attachment owner" }
  end

  class MethodBinding
    attr_reader :name, :signature, :symbol

    def initialize(owner, name, signature, singleton)
      @name, @signature, @singleton = name, signature, singleton
      @symbol = "gs_#{owner.downcase}_#{name}"
      @result = Spinel.conversion(signature.result) unless signature.result == "void"
      @params, @types, @values, @native, @checks = [], [], [], [], []
      @args = signature.arguments.each_index.map { "arg#{it}" }
      if singleton
        @receiver = "#{owner}::get_singleton()"
      else
        @receiver = "Object::cast_to<#{owner}>(ObjectDB::get_instance(id))"
        parameter("uint64_t id", "uint64", "@native_id || Godot.gs_current_id")
      end
      @args.zip(signature.arguments).each { |key, kind| argument(key, kind) }
      signature.defaults.each.with_index(@args.size - signature.defaults.size) do |value, i|
        @args[i] += " = " + { '&""' => '""', "null" => "nil" }.fetch(value, value)
      end
      parameter("void *out", "ptr", "Godot.#{@result.buffer}") if @result&.buffer
    end

    def parameter(param, type, value)
      @params << param
      @types << ":#{type}"
      @values << value
    end

    def argument(key, kind)
      conv = Spinel.conversion(kind)
      if REFERENCES.include?(kind)
        parameter("uint64_t #{key}", "uint64", %Q[Godot.object_id_for(#{key}, "#{kind}")])
        @checks << "auto *#{key}_ptr = Object::cast_to<#{kind}>(ObjectDB::get_instance(#{key}));"
        @checks << "if (#{key} && !#{key}_ptr) self = nullptr;"
        @native << (RETAINED.include?(kind) ? "Ref<#{kind}>(#{key}_ptr)" : "#{key}_ptr")
      elsif conv.fields.empty?
        parameter("#{conv.abi} #{key}", conv.ffi || conv.abi, conv.ruby_arg(key))
        @native << conv.cpp_arg(key)
      else
        parts = conv.components.map do |field|
          part = "#{key}_#{field.tr(".", "_")}"
          parameter("#{conv.abi} #{part}", conv.ffi || conv.abi, "#{key}.#{field}")
          part
        end
        @native << "#{conv.native}(#{parts.join(", ")})"
      end
    end

    def return_type
      @result && !@result.buffer ? @result.abi : "void"
    end

    def emit_ffi(ffi)
      ffi << "ffi_func :#{symbol}, [#{@types.join(", ")}], :#{@result&.ffi || return_type}"
    end

    def ruby_method
      prefix = @singleton ? "self." : ""
      comparison = signature.result == "bool" ? " != 0" : ""
      ruby = ["def #{prefix}#{name}(#{@args.join(", ")})", "Godot.#{symbol}(#{@values.join(", ")})#{comparison}"]
      result = @result
      if REFERENCES.include?(signature.result)
        ruby[-1] = "id = " + ruby[-1]
        ruby << "return nil if id == 0"
        if BORROWED.include?(result.native)
          ruby.push("script = $node_scripts[id]", "return script if script.is_a?(Godot::#{result.native})")
        end
        ruby << "Godot::#{result.native}.new.__bind(id)"
      elsif result&.buffer
        reads = result.components.map { "Godot.read_#{result.buffer}_#{it.tr(".", "_")}(Godot.#{result.buffer})" }
        reads = reads.each_slice(2).map { |x, y| "Godot::Vector2.new(#{x}, #{y})" } if result.component == "Vector2"
        ruby << "Godot::#{result.native}.new(#{reads.join(", ")})"
      end
      ruby << "end"
    end

    def emit_cpp(cpp)
      result = @result
      cpp.push("extern \"C\" GDE_EXPORT #{return_type} #{symbol}(#{@params.join(", ")}) {", "auto *self = #{@receiver};", *@checks)
      call = "self->#{name}(#{@native.join(", ")})"
      call = "retain_resource(#{call})" if RETAINED.include?(signature.result)
      call = "borrow_node(#{call})" if BORROWED.include?(signature.result)
      call = "static_cast<int64_t>(#{call})" if signature.result.start_with?(*NAMED)
      call = "as_utf8(String(#{call}))" if result&.ffi == "str"
      if result&.buffer
        fields = result.cpp_components.map { "double(#{it})" }.join(", ")
        cpp.push("#{result.native} value = self ? #{call} : #{result.fallback};",
                 "#{result.abi} parts[] = {#{fields}};", "std::memcpy(out, parts, sizeof(parts));", "ERR_FAIL_NULL(self);")
      elsif result
        cpp.push("ERR_FAIL_NULL_V(self, #{result.fallback});", "return #{call};")
      else
        cpp.push("ERR_FAIL_NULL(self);", "#{call};")
      end
      cpp << "}"
    end
  end

  def emit_value_type(conv, builtin, ffi, ruby)
    fields = conv.fields
    members = builtin.fetch("members").first(fields.size)
    constructor = members
    if conv.native == "Transform2D"
      constructor = %w[x_axis y_axis origin].map { { "name" => it, "type" => "Vector2" } }
    end
    unless members.map { it["name"] } == fields && members.all? { it["type"] == conv.component } && builtin.fetch("constructors").any? { it["arguments"] == constructor }
      raise ArgumentError, "Unsupported #{conv.native} layout or constructor"
    end
    ffi << "ffi_buffer :#{conv.buffer}, #{8 * conv.components.size}"
    conv.components.each_with_index { |f, i| ffi << "ffi_read_f64 :read_#{conv.buffer}_#{f.tr(".", "_")}, #{8 * i}" }
    ruby.push("class #{conv.native}", "def initialize(#{fields.join(", ")})")
    copy = lambda do |value|
      case conv.component
      when "Vector2" then "Godot::Vector2.new(#{value}.x, #{value}.y)"
      when "int" then "#{value}.to_i"
      else "#{value}.to_f"
      end
    end
    fields.each { ruby << "@#{it} = #{copy.call(it)}" }
    ruby << "end"
    fields.each { |f| ruby.push("def #{f}", "@#{f}", "end", "def #{f}=(value)", "@#{f} = #{copy.call("value")}", "end") }
    ruby << "end"
  end

  class BindingGenerator
    attr_accessor :ffi, :ruby, :cpp, :bindings, :builtins, :selection, :classes, :singletons, :enums
    attr_reader :ruby_source, :cpp_source, :report

    def initialize(api, selection = nil)
      @api, @selection = api, selection
      @bindings, @report, @chunks, @start = {}, [], [], 0
    end

    def main(&update)
      load_api
      [*BASES, *selection.targets].each { discover_class(it) }
      generate_ruby
      generate_cpp
      format_sources
      write_files(&update)
    end

    def load_api
      @selection ||= Selection.new(@api, PROFILES.fetch(Spinel.profile))
      @enums = Spinel.named_types(@api)
      @classes = selection.classes
      @builtins = Spinel.index(@api.fetch("builtin_classes"))
      @singletons = selection.singletons
    end

    def discover_class(owner)
      return if bindings.key?(owner)
      cls = classes.fetch(owner)
      parent = cls["inherits"]
      discover_class(parent) if parent
      singleton = singletons.include?(owner)
      methods, properties, signals = {}, {}, {}
      if selection.targets.include?(owner)
        lookups = selection.lookups.values
        methods, properties, skipped = Spinel.discover(cls, enums, classes:, enabled: selection.targets, lookups:)
        selection.dependencies(methods)
        report.concat(skipped)
        signals, skipped = Spinel.discover_signals(cls, methods, properties, lookups)
        if singleton
          skipped.concat(Spinel.singleton_exclusions(owner, signals))
          signals = {}
        end
        report.concat(skipped)
      end
      wrappers = methods.map { |name, sig| MethodBinding.new(owner, name, sig, singleton) }
      bindings[owner] = ClassBinding.new(parent, singleton, wrappers, properties, signals)
    end

    def generate_ruby
      @ffi = ["module Godot", "ffi_func :gs_current_id, [], :uint64", "ffi_func :gs_child_id, [:uint64, :str, :str, :str], :uint64"]
      @ruby = []
      TYPES.each { |name, conv| Spinel.emit_value_type(conv, builtins.fetch(name), ffi, ruby) if conv.buffer }
      @fixed_ffi = ffi.dup
      used = Set.new
      bindings.each do |owner, binding|
        emit_class(owner, binding)
        binding.methods.each do |method|
          sig = method.signature
          used.merge(sig.arguments + [sig.result])
        end
      end
      @used_enums = (used.to_a & enums.keys).sort.to_h { [it.split("::").last, enums[it]] }
      @used_enums.each do |qualified, values|
        scope, _, name = qualified.rpartition(".")
        ruby << "class #{scope}" unless scope.empty?
        ruby << "module #{name}"
        values.each { ruby << "#{it["name"]} = #{it["value"]}" }
        ruby << "end"
        ruby << "end" unless scope.empty?
      end
      ruby << "end"
    end

    def emit_class(owner, binding)
      ruby << "class #{owner}" + (binding.parent ? " < #{binding.parent}" : "")
      emit_child_lookups(owner) if %w[Node SceneTree].include?(owner)
      if owner == "Object"
        ruby.push("def __bind(id)", "@native_id = id", "self", "end", "def __native_id", "@native_id", "end")
      elsif owner == "Node"
        ruby.push("def __bind(id)", "@native_id = id", '@path = "."', "@connections = []", "self", "end")
      end
      binding.signals.each do |name, arity|
        wrapper(name, ["def #{name}", %Q[$node_scripts[Godot.gs_current_id].__signal(@native_id, "#{name}", #{arity})], "end"])
      end
      binding.methods.each do |method|
        method.emit_ffi(ffi)
        wrapper(method.name, method.ruby_method, method.symbol)
      end
      prefix = binding.singleton ? "self." : ""
      binding.properties.each do |key, (getter, setter)|
        wrapper(key, ["def #{prefix}#{key}", "#{getter}()", "end"]) if key != getter
        wrapper(key, ["def #{prefix}#{key}=(value)", "#{setter}(value)", "end"]) if setter && !setter.empty?
      end
      ruby << "end"
    end

    def emit_child_lookups(owner)
      root = owner == "SceneTree" ? 'Godot.gs_current_id, "."' : '@native_id || Godot.gs_current_id, @path || "."'
      selection.lookups.each do |target, name|
        next unless bindings[target] && !bindings[target].singleton
        wrapper(name, ["def #{name}(path)", %Q[id = Godot.gs_child_id(#{root}, path, "#{target}")],
                       "return nil if id == 0", "script = $node_scripts[id]", "return script if script.is_a?(Godot::#{target})",
                       "Godot::#{target}.new.__bind(id)", "end"])
      end
    end

    def wrapper(name, lines, symbol = nil)
      flush_required
      @chunks << [name, symbol, symbol ? ffi.last : "", lines.join("\n")]
      ruby.concat(lines)
      @start = ruby.size
    end

    # Class shells, value types, enums and identity helpers are unconditional.
    def flush_required
      return if @start >= ruby.length
      @chunks << ["", nil, "", ruby[@start..].join("\n")]
      @start = ruby.length
    end

    def compiler_index
      flush_required
      properties = bindings.values.flat_map { |b| b.properties.map { |key, pair| [key, *pair] } }
      { "ffi" => @fixed_ffi, "chunks" => @chunks, "properties" => properties }
    end

    def generate_cpp
      @cpp = selection.headers.sort.map { "#include <godot_cpp/classes/#{Spinel.header(it)}>" }
      bindings.each_value { |binding| binding.methods.each { it.emit_cpp(cpp) } }
    end

    def format_source(lines, *command)
      output, status = Open3.capture2("mise", "exec", "--", *command, stdin_data: lines.join("\n"))
      raise "#{command.first} failed" unless status.success?
      output
    end

    def format_sources
      @ruby_source = format_source(ffi + ruby, "rufo", "--simple-exit")
      @cpp_source = format_source(cpp, "clang-format", "--style=file:.clang-format", "--assume-filename=bindings.cpp", "--fail-on-incomplete-format")
    end

    def write_files
      yield "build/bindings-skipped.txt", report.map { "#{it}\n" }.join
      yield "build/bindings.rb", ruby_source
      yield "build/wrappers.json", JSON.generate(compiler_index)
      yield "build/bindings.inc", cpp_source
      metadata = [bindings, TYPES, selection.lookups, REFERENCES, @used_enums]
      yield "build/bindings.rbs", BindingRBS.render(*metadata)
      yield "build/spinel.rbs", BindingRBS.render(*metadata, pins: true)
    end

    def reserved_names
      BASES.to_h do |base|
        names = Set.new(["export", *selection.lookups.values])
        owner = base
        while owner
          cls = classes.fetch(owner)
          %w[methods properties signals].each { |key| cls.fetch(key, []).each { names.add(it.fetch("name")) } }
          owner = cls["inherits"]
        end
        [base, names]
      end
    end
  end

  def generate_bindings(&update)
    generator = BindingGenerator.new(JSON.load_file("build/extension_api.json"))
    generator.main(&update)
    yield "build/profile.json", JSON.pretty_generate(generator.selection.native) + "\n"
    generator.reserved_names
  end
end
