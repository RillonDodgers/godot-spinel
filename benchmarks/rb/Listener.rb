class Listener < Godot::Node2D
  def _ready
    @calls = 0
    hidden.connect do
      @calls += 1
      self.position = Godot::Vector2.new(@calls, 0) if @calls == 20000
    end
  end
end
