class CheckBindings < Godot::SceneTree
  def _initialize
    unless add_scene("res://player.tscn", "Player")
      quit(1)
      return
    end
    player = get_node_2d("Player")
    # The same native ID must resolve to the same attachment across callbacks.
    other = player.spawn_scene("res://player.tscn", "Other", 5.0, 0.0)
    arrow = other.get_node_2d("Arrow")
    GC.start
    unless other.is_a?(Player) && other.equal?(get_node_2d("Player/Other")) &&
           other.equal?(player.get_node_2d("Other")) && !other.equal?(player) &&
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
    plain = player.get_node_2d("Other")
    plain.position = Godot::Vector2.new(7.0, 0.0)
    plain.set_script("res://player.rb")
    replacement = player.get_node_2d("Other")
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
      quit(0)
    else
      puts "FAIL: position (#{point.x}, #{point.y}), tip (#{tip.x}, #{tip.y}), degrees #{player.rotation_degrees}"
      quit(1)
    end
  end
end
