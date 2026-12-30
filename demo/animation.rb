class AnimationPanel < Godot::Control
  def _ready
    button = get_node("Play")
    button.button_mask = Godot::MouseButtonMask::MOUSE_BUTTON_MASK_LEFT | Godot::MouseButtonMask::MOUSE_BUTTON_MASK_RIGHT
    sprite = get_node("Sprite")
    timer = get_node("Timer")
    status = get_node("Status")
    @stops = 0
    button.pressed.connect do
      sprite.play
      timer.start
      status.set_text("Playing")
    end
    timer.timeout.connect do
      sprite.stop
      @stops += 1
      status.set_text("Stopped #{@stops}")
    end
  end
end
