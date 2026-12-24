class ExpandedProbe < Godot::Node2D
  def _ready
    return unless Godot::InputMap.has_action("ui_left")
    return unless Godot::Time.get_ticks_msec >= 0
    get_grid_container("Grid").columns = 3
    get_line_2d("Line").width = 7.0
  end
end
