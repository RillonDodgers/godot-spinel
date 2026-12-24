class Hazard < Godot::Area2D
  def _ready
	body_entered.connect do |body|
	  player = body.ruby_script
	  player.respawn if player.is_a?(PlatformPlayer)
	end
  end
end
