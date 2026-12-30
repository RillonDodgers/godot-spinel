class RuntimeProbe < Godot::Node3D
  def make_current
    @calls = (@calls || 0) + 1
    super
  end

  def get_fov
    super + 1.0
  end

  def _ready
    raise "script identity" unless get_node(".").equal?(self)
    camera = Godot::Camera3D.new
    camera.set_script("res://native_camera.rb")
    camera.name = "Second"
    add_child(camera)
    second = get_node("Second")
    second.make_current
    raise "concrete override" unless second.calls == 1 && get_viewport.get_camera_3d.equal?(second)
    make_current
    raise "delegated override" unless @calls == 1 && get_viewport.get_camera_3d.equal?(self)
    self.fov = 70.0
    raise "native super" unless get_node(".").get_fov == 71.0
    test_missing
    test_values
    list = Godot::ItemList.new
    list.name = "Items"
    add_child(list)
    list.item_clicked.connect do |index, point, button|
      raise "signal arguments" unless index == 3 && point.y == 9.0 && button == 1
      set_meta("received", true)
    end
    area = Godot::Area3D.new
    area.name = "Area"
    add_child(area)
    area.body_shape_entered.connect do |rid, body, shape, local|
      raise "area signal" unless rid.is_a?(Godot::RID) && body.equal?(self) && shape == 4 && local == 2
      set_meta("area_signal", true)
    end
    @child = detached_branch
    @step = 0
  end

  def test_missing
    begin
      get_node("Missing")
    rescue RuntimeError
      return if get_node_or_null("Missing").nil?
    end
    raise "required lookup"
  end

  def test_values
    box = Godot::BoxMesh.new
    box.size = Godot::Vector3.new(1, 2, 3)
    mesh = Godot::MeshInstance3D.new
    mesh.mesh = box
    raise "resource" unless mesh.mesh.equal?(box) && mesh.mesh.size.z == 3.0
    mesh.process_mode = Godot::Node::ProcessMode::PROCESS_MODE_DISABLED
    raise "enum" unless mesh.process_mode == 4
    mesh.set_meta("data", {"values" => [1, 2, 3], "present" => nil})
    data = mesh.get_meta("data")
    raise "nil entry" unless data.key?("present") && data["present"].nil? && !data.key?("missing")
    raise "metadata" unless mesh.get_meta("data")["values"][1] == 2
    line = Godot::Line2D.new
    line.points = [Godot::Vector2.new(1, 2), Godot::Vector2.new(3, 4)]
    raise "packed array" unless line.points[1].x == 3
    raise "typed object list" unless get_tree.root.get_children.include?(self)
    value = mesh.transform
    value.origin.x = 12.0
    mesh.transform = value
    value.origin.x = 42.0
    raise "3D value copy" unless mesh.transform.origin.x == 12.0 && mesh.transform.basis.y.y == 1.0
    raise "camera RID" unless get_camera_rid.is_a?(Godot::RID)
    sprite = Godot::Sprite3D.new
    sprite.axis = Godot::Vector3::Axis::AXIS_X
    raise "axis" unless sprite.axis == 0
    sprite.queue_free
    remote = Godot::RemoteTransform3D.new
    remote.remote_path = "../Second"
    raise "path" unless remote.remote_path == "../Second"
    remote.queue_free
    particles = Godot::CPUParticles3D.new
    particles.angular_velocity_max = 87.0
    raise "indexed property" unless particles.angular_velocity_max == 87.0
    particles.queue_free
    mesh.set_meta("mixed", [true, "東京", nil, box])
    mixed = mesh.get_meta("mixed")
    raise "mixed variants" unless mixed[0] && mixed[1] == "東京" && mixed[2].nil? && mixed[3].equal?(box)
    mesh.queue_free
    line.queue_free
  end

  def detached_branch
    branch = Godot::Node.new
    add_child(branch)
    child = Godot::Camera3D.new
    branch.add_child(child)
    borrowed = get_node("Borrowed")
    remove_child(borrowed)
    branch.add_child(borrowed)
    sibling = Godot::Node2D.new
    sibling.name = "Sibling"
    branch.add_child(sibling)
    sibling.set_script("res://pool_member.rb")
    branch.get_node("Sibling").keep_branch(branch)
    set_meta("branch", branch.get_instance_id)
    remove_child(branch)
    child
  end

  def _process(delta)
    @step += 1
    if @step == 1
      GC.start
      parent = @child.get_parent
      raise "detached hierarchy" unless parent.get_children[0].equal?(@child)
      raise "sibling attachment" unless parent.get_node("Sibling").is_a?(PoolMember)
      add_child(parent)
      remove_child(parent)
      @child = nil
    elsif @step == 2
      GC.start
      GC.start
      set_meta("done", true)
    end
  end
end
