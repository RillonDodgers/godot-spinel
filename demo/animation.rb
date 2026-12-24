class AnimationPanel < Godot::Control
  def _ready
    button = get_base_button("Play")
    button.button_mask = Godot::MouseButtonMask::MOUSE_BUTTON_MASK_LEFT | Godot::MouseButtonMask::MOUSE_BUTTON_MASK_RIGHT
    sprite = get_animated_sprite_2d("Sprite")
    timer = get_timer("Timer")
    status = get_label("Status")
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
