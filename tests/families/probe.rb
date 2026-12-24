class FamilyProbe < Godot::Node2D
  def _ready
    @bar = get_progress_bar("Bar")
    @ray = get_ray_cast_2d("Ray")
    @gone = get_color_rect("Gone")
    return if get_progress_bar("Fill") || get_ray_cast_2d("Missing")
    @changes = 0
    @bar.changed.connect { @changes += 1 }
    GC.start
    @bar.max_value = 200.0
    return unless @changes == 1
    @bar.value = 75.0
    @bar.show_percentage = false
    return unless get_range("Bar").value == 75.0
    get_color_rect("Fill").color = Godot::Color.new(1, 0, 0, 1)
    get_polygon_2d("Triangle").color = Godot::Color.new(0, 1, 0, 1)
    @gone.queue_free
    @pending = true
  end

  def _physics_process(delta)
    return unless @pending && !get_color_rect("Gone")
    @pending = false
    GC.start
    return if @gone.__native_id != 0
    @ray.target_position = Godot::Vector2.new(0, 100)
    @ray.force_raycast_update
    return unless @ray.is_colliding && @ray.get_collision_point.y == 50.0
    @bar.value = 125.0
  end
end
