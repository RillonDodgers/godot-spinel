require_relative "lib/movement"

class Player < Godot::Node2D
  def initialize
    @step = Godot::Vector2.new(0.0, 0.0)
  end

  def _process(delta)
    @step.x = Movement.distance(delta)
    translate(@step)
  end
end
