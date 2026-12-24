class PlatformPlayer < Godot::CharacterBody2D
  def _physics_process(delta)
	motion = velocity
	motion.x = Godot::Input.get_axis("ui_left", "ui_right") * 360.0
	if is_on_floor
	  if Godot::Input.is_action_just_pressed("ui_accept")
		motion.y = -1180.0
	  end
	else
	  motion.y += 1700.0 * delta
	end
	self.velocity = motion
	move_and_slide
  end
end
