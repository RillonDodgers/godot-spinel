require_relative "candidates"

module Spinel
  # Lifecycle dispatch is independent of the set of child lookup helpers.
  DEMO_LOOKUPS = ["Node2D", "Control", "Label", "Camera2D", "Sprite2D", "AnimatedSprite2D",
                  "BaseButton", "Button", "Timer"]
  NODE_BASES = [*DEMO_LOOKUPS, "CharacterBody2D", "Area2D"]
  BASES = [*NODE_BASES, "SceneTree"]
  RETAINED = ["KinematicCollision2D", "Texture2D"]
  DEMO = [*NODE_BASES, "CanvasItem", "CollisionObject2D", "PhysicsBody2D", "Input", "Engine", *RETAINED]
  BRIDGE = ["ScriptLanguageExtension", "ScriptExtension", "ResourceFormatLoader", "ResourceFormatSaver",
            "ResourceLoader", "ResourceSaver", "EngineDebugger", "FileAccess", "ProjectSettings", "OS",
            "PackedScene", "Window", *BASES]
  FAMILIES = {
    "meters" => ["ProgressBar", "ColorRect"],
    "geometry" => ["Polygon2D", "RayCast2D"],
    "widgets" => ["Range+", "Container+", "BaseButton+", "TextureRect", "Panel", "LineEdit", "Separator+"],
    "world" => ["PhysicsBody2D+", "Light2D+", "CollisionShape2D", "CollisionPolygon2D", "Line2D",
                "Path2D", "PathFollow2D", "Marker2D", "VisibleOnScreenNotifier2D+", "RemoteTransform2D",
                "ShapeCast2D", "AudioStreamPlayer2D", "LightOccluder2D", "Parallax2D"],
    "rendering" => ["RenderingServer"],
    "services" => ["Time", "Performance", "Geometry2D", "InputMap", "TranslationServer", "AudioServer"],
  }

  PROFILES = { "demo" => [], "expanded" => FAMILIES.keys - ["rendering"], "pulse" => ["rendering"] }

  def profile
    name = ENV.fetch("SPINEL_PROFILE", "demo")
    raise ArgumentError, "Unknown SPINEL_PROFILE '#{name}', choose from #{PROFILES.keys}" unless PROFILES.key?(name)
    name
  end

  class Selection
    attr_reader :classes, :singletons, :targets, :lookups, :headers

    def initialize(api, families = [], required = DEMO)
      @classes = api.fetch("classes").to_h { [it.fetch("name"), it] }
      @singletons = api.fetch("singletons", []).map { it.fetch("type") }.to_set
      @targets = required.dup
      @lookups = {}
      @headers = Set.new
      families.each do |family|
        FAMILIES.fetch(family).each do |name|
          root = name.delete_suffix("+")
          add(root)
          next if root == name
          classes.keys.sort.each do |child|
            add(child) if classes[child].fetch("api_type", "core") == "core" && Spinel.ancestors_of(classes, child).include?(root)
          end
        end
      end
      targets.each do |name|
        raise ArgumentError, "missing class #{name}" unless classes.key?(name)
        headers.add(name)
        next if singletons.include?(name)
        next unless DEMO_LOOKUPS.include?(name) || (!DEMO.include?(name) && Spinel.ancestors_of(classes, name).include?("Node"))
        key = Spinel.lookup(name)
        raise ArgumentError, "conflicting lookup #{key}" if lookups.value?(key)
        lookups[name] = key
      end
    end

    def add(name)
      return if targets.include?(name)
      raise ArgumentError, "missing class #{name}" unless classes.key?(name)
      candidate = Candidate.new(name, classes, singletons, RETAINED)
      raise ArgumentError, "#{name}: #{candidate.reason}" unless candidate.reason.empty?
      if candidate.receiver == "scene node"
        candidate.parents.reverse_each { |parent| add(parent) if Spinel.ancestors_of(classes, parent).include?("Node") }
      end
      targets << name
    end

    def dependencies(methods)
      headers.merge(Spinel.enum_owners(methods))
    end

    def native(bridge = BRIDGE)
      enabled = headers | bridge
      enabled.sort.each { enabled.merge(Spinel.ancestors_of(classes, it)) }
      missing = enabled.to_a - classes.keys
      raise ArgumentError, "missing native dependencies: #{missing.sort}" unless missing.empty?
      enabled.sort.each do |name|
        raise ArgumentError, "editor-only native dependency: #{name}" unless classes[name].fetch("api_type", "core") == "core"
      end
      { "enabled_classes" => enabled.sort }
    end
  end
end
