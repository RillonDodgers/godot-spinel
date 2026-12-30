module Spinel
  extend self

  def profile
    name = ENV.fetch("SPINEL_PROFILE", "runtime")
    raise ArgumentError, "Unknown SPINEL_PROFILE '#{name}', use runtime" unless name == "runtime"
    name
  end

  def ancestors_of(classes, name)
    chain = []
    while (name = classes.fetch(name)["inherits"])
      raise ArgumentError, "cyclic inheritance at #{name}" if chain.include?(name)
      chain << name
    end
    chain
  end

  # godot-cpp only needs the classes referenced by the host bridge. The
  # method table uses the GDExtension ABI for the entire gameplay inventory.
  class Selection
    BRIDGE = %w[ScriptLanguageExtension ScriptExtension ResourceFormatLoader ResourceFormatSaver
                ResourceLoader ResourceSaver EngineDebugger FileAccess ProjectSettings OS
                PackedScene Window SceneTree Node2D Control Engine].freeze

    def initialize(api)
      @classes = api.fetch("classes").to_h { [it.fetch("name"), it] }
    end

    def native(bridge = BRIDGE)
      enabled = bridge.flat_map { [it, *Spinel.ancestors_of(@classes, it)] }.uniq.sort
      enabled.each do |name|
        raise ArgumentError, "editor-only native dependency: #{name}" unless @classes[name].fetch("api_type") == "core"
      end
      { "enabled_classes" => enabled }
    end
  end
end
