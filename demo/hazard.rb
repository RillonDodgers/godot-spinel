class Hazard < Godot::Area2D
  export :restart_from_start, default: false

  def _ready
	body_entered.connect do |body|
	  player = body.ruby_script
	  player.respawn(restart_from_start) if player.is_a?(PlatformPlayer)
	end
  end
end
