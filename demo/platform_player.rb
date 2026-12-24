class PlatformPlayer < Godot::CharacterBody2D
  def initialize
	@respawn = false
  end

  def respawn
	@respawn = true
  end

  def _physics_process(delta)
	if @respawn
	  # Move on the next tick, outside the physics server's overlap callback.
      section = (position.x / 1280.0).to_i
      self.position = Godot::Vector2.new(section * 1280.0 + 144.0, 490.0)
      self.velocity = Godot::Vector2.new(0.0, 0.0)
      @respawn = false
      return
    end

    motion = velocity
    motion.x = Godot::Input.get_axis("ui_left", "ui_right") * 360.0
    if is_on_floor
      motion.y = -760.0 if Godot::Input.is_action_just_pressed("ui_accept")
    else
      motion.y += 1700.0 * delta
    end
    self.velocity = motion
    move_and_slide
  end
end
