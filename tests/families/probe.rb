class FamilyProbe < Godot::Node2D
  def _ready
    @bar = get_node("Bar")
    @ray = get_node("Ray")
    @gone = get_node("Gone")
    return if get_node("Fill").is_a?(Godot::ProgressBar) || get_node_or_null("Missing")
    @changes = 0
    @bar.changed.connect { @changes += 1 }
    GC.start
    @bar.max_value = 200.0
    return unless @changes == 1
    @bar.value = 75.0
    @bar.show_percentage = false
    return unless get_node("Bar").value == 75.0
    get_node("Fill").color = Godot::Color.new(1, 0, 0, 1)
    get_node("Triangle").color = Godot::Color.new(0, 1, 0, 1)
    @gone.queue_free
    @pending = true
  end

  def _physics_process(delta)
    return unless @pending && !get_node_or_null("Gone")
    @pending = false
    GC.start
    return if @gone.class_name != ""
    @ray.target_position = Godot::Vector2.new(0, 100)
    @ray.force_raycast_update
    return unless @ray.is_colliding && @ray.get_collision_point.y == 50.0
    @bar.value = 125.0
  end
end
