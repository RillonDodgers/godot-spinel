class CheckBindings < Godot::SceneTree
  def _initialize
    unless add_scene("res://player.tscn", "Player")
      quit(1)
      return
    end
    player = get_node("Player")
    # The same native ID must resolve to the same attachment across callbacks.
    other = player.spawn_scene("res://player.tscn", "Other", 5.0, 0.0)
    arrow = other.get_node("Arrow")
    GC.start
    unless other.is_a?(Player) && other.equal?(get_node("Player/Other")) &&
           other.equal?(player.get_node("Other")) && !other.equal?(player) &&
           other.script_path == "res://player.rb" && other.get_node("Arrow").class_name == "Polygon2D"
      puts "FAIL: spawned script identity or relative lookup"
      quit(1)
      return
    end
    unless arrow.is_a?(Godot::Node2D) && !arrow.is_a?(Player) && arrow.class_name == "Polygon2D"
      puts "FAIL: native node fallback"
      quit(1)
      return
    end
    other.set_script("")
    plain = player.get_node("Other")
    plain.position = Godot::Vector2.new(7.0, 0.0)
    GC.start
    raise "detachment invalidated a held reference" unless other.position.x == 7.0
    plain.set_script("res://player.rb")
    replacement = player.get_node("Other")
    if plain.is_a?(Player) || !replacement.is_a?(Player) || replacement.equal?(other) || replacement.position.x != 7.0
      puts "FAIL: detach and reattach resolution"
      quit(1)
      return
    end
    replacement.queue_free
    puts "PASS: scripted node identity, native fallback and reattachment"
    player.visible = false
    player.z_index = 17
    player.modulate = Godot::Color.new(0.25, 0.5, 0.75, 1.0)
    tint = player.modulate
    player.modulate = Godot::Color.new(1.0, 1.0, 1.0, 1.0)
    if player.visible || player.z_index != 17 || tint.g != 0.5 || player.modulate.g != 1.0
      puts "FAIL: inherited CanvasItem conversions"
      quit(1)
      return
    end
    unless Godot::Engine.physics_ticks_per_second > 0 && Godot::Engine.has_singleton("Input") &&
           Godot::Engine.get_architecture_name != ""
      puts "FAIL: Engine singleton conversions"
      quit(1)
      return
    end
    player.global_position = Godot::Vector2.new(10.0, 20.0)
    player.rotation_degrees = 90.0
    player.global_translate(Godot::Vector2.new(3.0, -4.0))
    point = player.global_position
    tip = player.to_global(Godot::Vector2.new(1.0, 0.0))
    if (point.x - 13.0).abs < 0.001 && (point.y - 16.0).abs < 0.001 &&
       (tip.x - 13.0).abs < 0.001 && (tip.y - 17.0).abs < 0.001 &&
       (player.rotation_degrees - 90.0).abs < 0.001
      puts "PASS: global translation and 90 degree rotation"
      @frames = 0
    else
      puts "FAIL: position (#{point.x}, #{point.y}), tip (#{tip.x}, #{tip.y}), degrees #{player.rotation_degrees}"
      quit(1)
    end
  end

  def check_children
    unless add_scene("res://check_children.tscn", "Children")
      quit(1)
      return
    end
    root = get_node("Children")
    camera = root.get_node("Camera")
    @sprite = camera && camera.get_node("../Sprite")
    label = get_node("Children/Score")
    unless camera && @sprite && label && root.get_node_or_null("Missing").nil? &&
           !root.get_node("Sprite").is_a?(Godot::Label) && !root.get_node("Score").is_a?(Godot::Node2D)
      puts "FAIL: required and optional child lookup"
      quit(1)
      return
    end
    @sprite.region_enabled = true
    @sprite.region_rect = Godot::Rect2.new(Godot::Vector2.new(32, 0), Godot::Vector2.new(32, 32))
    rect = @sprite.region_rect
    rect.position.x = 0
    player = get_node("Player")
    bounds = player.get_viewport_rect
    corner = bounds.position.x + bounds.size.x
    player.position = Godot::Vector2.new((corner + 10).clamp(bounds.position.x, corner), 20)
    if corner <= 0 || player.position.x != corner || @sprite.region_rect.position.x != 32
      puts "FAIL: viewport clamp or sprite region"
      quit(1)
      return
    end
    player.transform = Godot::Transform2D.new(Godot::Vector2.new(0, 2), Godot::Vector2.new(-3, 0),
                                             Godot::Vector2.new(10, 20))
    snapshot = player.global_transform
    snapshot.origin.x = 99
    snapshot.x.y = 4
    GC.start
    value = player.transform
    if value.x.y != 2 || value.y.x != -3 || value.origin.x != 10 || (player.rotation_degrees - 90).abs > 0.001
      puts "FAIL: transform basis, origin or copy"
      quit(1)
      return
    end
    camera.zoom = Godot::Vector2.new(2.0, 3.0)
    @sprite.flip_h = true
    label.set_text("Score 42")
    GC.start
    unless get_node("Children/Camera").zoom.y == 3.0 &&
           get_node("Children/Sprite").flip_h && root.get_node("Score").text == "Score 42"
      puts "FAIL: native child state"
      quit(1)
      return
    end
    @probe = root.get_node("Sprite")
  end

  def _process(delta)
    @frames += 1
    if @frames == 1
      check_children
      return
    end
    if @frames == 2
      probe = get_node("Children/Sprite")
      @sprite.visible = false
      unless probe.is_a?(SignalProbe) && probe.equal?(@probe) && probe.position.x == 3.0 && probe.position.y == 7.0
        puts "FAIL: child lookup lost the attached script or its signal connections"
        quit(1)
        return
      end
      @sprite.queue_free
      return
    end
    if get_node_or_null("Children/Sprite") || @sprite.get_node_or_null("../Camera") || @sprite.class_name != ""
      puts "FAIL: freed child resolved"
      quit(1)
    else
      puts "PASS: concrete children, zoom, flip, text and freed IDs"
      quit(0)
    end
  end
end
