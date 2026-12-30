module ApiFixtures
  private

  def api_class(name, **attributes)
    { "name" => name, "api_type" => "core", "is_instantiable" => true }.merge(attributes.transform_keys(&:to_s))
  end

  def api_method(name, args = [], result = "void", default: nil, **flags)
    arguments = args.map.with_index do |type, index|
      { "name" => "a#{index}", "type" => type }
    end
    arguments.last["default_value"] = default if default
    {
      "name" => name,
      "arguments" => arguments,
      "return_value" => { "type" => result },
    }.merge(flags.transform_keys(&:to_s))
  end

  def meter_hierarchy(*extra, gauge_methods: [])
    {
      "global_enums" => [], "singletons" => [], "builtin_classes" => [],
      "classes" => [
        api_class("SceneTree"),
        api_class("Node"),
        api_class("Gauge", inherits: "Node", methods: gauge_methods),
        api_class("Meter2D", inherits: "Gauge"),
        api_class("Modes"),
        *extra,
      ],
    }
  end
end
