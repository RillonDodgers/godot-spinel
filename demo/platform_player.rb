class PlatformPlayer < Godot::CharacterBody2D
  export :speed, default: 360.0
  export :jump_force, default: 760.0
  export :gravity, default: 1700.0

  def initialize
    @respawn = false
    @restart = false
  end

  def respawn(restart)
    @respawn = true
    @restart = restart
  end

  def _physics_process(delta)
    if @respawn
      # Move on the next tick, outside the physics server's overlap callback.
      section = @restart ? 0 : (position.x / 1280.0).to_i
      self.position = Godot::Vector2.new(section * 1280.0 + 144.0, 490.0)
      self.velocity = Godot::Vector2.new(0.0, 0.0)
      @respawn = false
      return
    end

    motion = velocity
    motion.x = Godot::Input.get_axis("ui_left", "ui_right") * speed
    if is_on_floor
      motion.y = -jump_force if Godot::Input.is_action_just_pressed("ui_accept")
    else
      motion.y += gravity * delta
    end
    self.velocity = motion
    move_and_slide
  end
end
