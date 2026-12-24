class Tick < Godot::Node2D
  def initialize
    @ticks = 0
  end

  def _process(delta)
    @ticks += 1
    self.position = Godot::Vector2.new(@ticks, 0) if @ticks == 300
  end
end
