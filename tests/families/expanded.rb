class ExpandedProbe < Godot::Node2D
  def _ready
    return unless Godot::InputMap.has_action("ui_left")
    return unless Godot::Time.get_ticks_msec >= 0
    get_node("Grid").columns = 3
    get_node("Line").width = 7.0
  end
end
