class Main < Godot::Control
  def initialize
    @frames = 0
    @elapsed = 0.0
  end

  def _ready
    @label = get_node("Label")
    @label.text = "Hello from Ruby!"
  end

  def _process(delta)
    @frames += 1
    @elapsed += delta
    @label.text = "Hello from Ruby!\nFrame #{@frames} · #{@elapsed.to_i}s"
  end
end
