class Pulse < Godot::Control
  def initialize
    @phase = 0.0
    @direction = 1.0
  end

  def _process(delta)
    @phase += delta * @direction
    if @phase >= 1.0
      @direction = -1.0
    elsif @phase <= 0.0
      @direction = 1.0
    end
    if Godot::Input.is_mouse_button_pressed(1)
      color = Godot::Color.new(1.0, 0.26, 0.12, 1.0)
    else
      color = Godot::Color.new(0.03, 0.22 + @phase * 0.58, 0.52 + @phase * 0.3, 1.0)
    end
    Godot::RenderingServer.set_default_clear_color(color)
  end
end
