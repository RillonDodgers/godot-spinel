class CheckBindings < Godot::SceneTree
  def _initialize
    unless add_scene("res://player.tscn", "Player")
      quit(1)
      return
    end
    player = get_node_2d("Player")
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
