# Run with a real display driver. Headless Godot always returns MOUSE_MODE_VISIBLE.
class CheckMouse < Godot::SceneTree
  def _initialize
    original = Godot::Input.mouse_mode
    Godot::Input.mouse_mode = Godot::Input::MouseMode::MOUSE_MODE_HIDDEN
    hidden = Godot::Input.mouse_mode
    Godot::Input.mouse_mode = original
    if hidden == Godot::Input::MouseMode::MOUSE_MODE_HIDDEN && Godot::Input.mouse_mode == original
      puts "PASS: mouse mode changed and restored"
      quit(0)
    else
      puts "FAIL: mouse mode requires a native display"
      quit(1)
    end
  end
end
