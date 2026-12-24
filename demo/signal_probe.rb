# Two subscriptions to one inherited zero-argument signal.
class SignalProbe < Godot::Node2D
  def _ready
    offset = Godot::Vector2.new(3.0, 0.0)
    hidden.connect { translate(offset) }
    hidden.connect { translate(Godot::Vector2.new(0.0, 7.0)) }
    GC.start
  end
end
