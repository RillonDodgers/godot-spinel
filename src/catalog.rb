# Compile Godot's API dump into fixed method slots. Both the public API and
# the project compiler use this inventory. No method names come from gameplay.
module Spinel
  class Catalog
    attr_reader :classes, :ids, :members, :nodes, :slots, :skipped, :singletons, :enums, :values
    Member = Data.define(:owner, :name, :target, :kind, :index, :static, :args, :result)
    HANDWRITTEN = %w[get_node get_node_or_null queue_free set_script set_process].freeze
    RUBY_NAMES = %w[begin initialize new send next object_id].freeze
    COMPONENTS = { "Rect2" => 2, "Rect2i" => 2, "AABB" => 2, "Plane" => 4, "Color" => 4 }.freeze

    def initialize(api)
      @classes = api.fetch("classes").select { it["api_type"] == "core" }.to_h { [it.fetch("name"), it] }
      @singletons = api.fetch("singletons").to_h { [it["type"], it["name"]] }
      @ids = classes.keys.sort_by { [parents(it).size, it] }.each.with_index(1).to_h
      @nodes = ids.keys.select { it == "Node" || parents(it).include?("Node") }
      @members, @skipped, @slots = {}, [], {}
      @values = api.fetch("builtin_classes").filter_map do |builtin|
        name = builtin["name"]
        fields = builtin["members"]
        [name, fields.first(COMPONENTS.fetch(name, fields.size)).to_h { [it["name"], it["type"]] }] if fields
      end.to_h
      @enums = {}
      add_enums(nil, api.fetch("global_enums"))
      api.fetch("builtin_classes").each { add_enums(it["name"], it.fetch("enums", [])) }
      ids.each_key { read_class(it) }
    end

    def parents(name)
      Spinel.ancestors_of(classes, name)
    end

    def bases
      [*nodes, "SceneTree"]
    end

    def reserved_names
      bases.to_h do |name|
        names = Set.new(%w[export script_path class_name spawn_scene get_node get_node_or_null])
        [name, *parents(name)].each do |type|
          members.fetch(type).each_key { names.add(it.delete_suffix("=")) }
        end
        [name, names]
      end
    end

    def constructible?(name)
      classes[name]["is_instantiable"] && !singletons.key?(name) &&
        (nodes.include?(name) || classes[name]["is_refcounted"])
    end

    private

    def add_enums(scope, list)
      list.each do |enum|
        path = [scope, enum["name"]].compact.join("::").gsub(".", "::")
        enums[path] = enum.fetch("values").to_h { [it["name"], it["value"]] }
      end
    end

    def read_class(owner)
      cls = classes.fetch(owner)
      members[owner] = {}
      add_enums(owner, cls.fetch("enums", []))
      cls.fetch("methods", []).each do |method|
        name = method.fetch("name")
        if method["is_virtual"]
          skipped << "#{owner}.#{name} (method): virtual callback"
          next
        end
        args = method.fetch("arguments", [])
        result = method.dig("return_value", "type") || "void"
        if [result, *args.map { it["type"] }].any? { it.include?("*") }
          skipped << "#{owner}.#{name} (method): native pointer"
          next
        end
        ruby_name = RUBY_NAMES.include?(name) ? "godot_#{name}" : name
        kind = if owner == "Node" && HANDWRITTEN.include?(name)
            :manual
          elsif method["is_vararg"]
            :vararg
          else
            :method
          end
        add(owner, ruby_name, method, kind, nil, method["is_static"], args, result)
      end
      cls.fetch("properties", []).each do |property|
        name = property.fetch("name")
        %w[getter setter].each do |role|
          method = property[role]
          next if method.to_s.empty?
          target = [owner, *parents(owner)].filter_map { members[it][method] }.first
          writing = role == "setter"
          unless target
            # Godot exposes some properties only through its property table.
            args = writing ? [{ "type" => property.fetch("type") }] : []
            add(owner, writing ? "#{name}=" : name, property, writing ? :write : :read,
                nil, false, args, writing ? "void" : property.fetch("type"))
            next
          end
          key = writing ? "#{name}=" : name
          next if key == method
          args = writing ? target.args.last(1) : []
          add(owner, key, target.target, :property, property["index"], target.static, args, target.result, target.owner)
        end
      end
      cls.fetch("signals", []).each do |signal|
        key = signal.fetch("name")
        key = "#{key}_signal" if members[owner].key?(key)
        add(owner, key, signal, :signal, nil, false, [], "BlockSignal")
      end
    end

    def add(owner, name, target, kind, index, static, args, result, declaring = owner)
      slots[name] ||= slots.length + 1
      members[owner][name] = Member.new(declaring, name, target, kind, index,
                                       static || singletons.key?(owner), args, result)
    end
  end
end
