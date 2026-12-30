require_relative "lib/nested/helper"
class Player < Godot::Node2D
  export :speed, default: 1
  def _ready
    self.position = Godot::Vector2.new((speed + Helper.value).to_f, 0.0)
  end
end
