class CheckExports < Godot::SceneTree
  def _initialize
    unless add_scene("res://platformer.tscn", "World")
      quit(1)
      return
    end
  end

  def _process(delta)
    world = get_node_2d("World").ruby_script
    player = get_node_2d("World/Player").ruby_script
    first = get_node_2d("World/Section0/Coin0").ruby_script
    second = get_node_2d("World/Section0/Coin1").ruby_script
    hazard = get_node_2d("World/Section0/Hazard").ruby_script
    world.score_prefix = "Test "
    player.speed = 123.5
    original = second.coin_value
    first.coin_value = original + 11
    hazard.restart_from_start = true
    GC.start
    if player.speed == 123.5 && world.score_prefix == "Test " &&
       first.coin_value == original + 11 && second.coin_value == original && hazard.restart_from_start
      puts "PASS: compiled Ruby export setters and independent coin instances"
      quit(0)
    else
      puts "FAIL: Ruby export round trip"
      quit(1)
    end
  end
end
