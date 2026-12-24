class CheckExports < Godot::SceneTree
  def _initialize
    unless add_scene("res://platformer.tscn", "World")
      quit(1)
      return
    end
  end

  def _process(delta)
    world = get_node_2d("World")
    player = get_node_2d("World/Player")
    first = get_node_2d("World/Section0/Coin0")
    second = get_node_2d("World/Section0/Coin1")
    hazard = get_node_2d("World/Section0/Hazard")
    player.motion_mode = Godot::CharacterBody2D::MotionMode::MOTION_MODE_FLOATING
    Godot::Input.mouse_mode = Godot::Input::MouseMode::MOUSE_MODE_VISIBLE
    if player.motion_mode != 1 || Godot::Input.mouse_mode != 0 ||
       Godot::Input.is_key_pressed(Godot::Key::KEY_SPACE) || Godot::Input.get_mouse_button_mask != 0
      puts "FAIL: enum round trip or unexpected headless input"
      quit(1)
      return
    end
    player.motion_mode = Godot::CharacterBody2D::MotionMode::MOTION_MODE_GROUNDED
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
