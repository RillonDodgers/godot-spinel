class Hazard < Godot::Area2D
  export :restart_from_start, default: false

  def _ready
    body_entered.connect do |body|
      body.respawn(restart_from_start) if body.is_a?(PlatformPlayer)
    end
  end
end
