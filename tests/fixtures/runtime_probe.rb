class RuntimeProbe < Godot::Node3D
  def get_fov
    super + 1.0
  end

  def _ready
    raise "script identity" unless get_node(".").equal?(self)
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
    mesh.set_meta("data", {"values" => [1, 2, 3]})
    raise "metadata" unless mesh.get_meta("data")["values"][1] == 2
    line = Godot::Line2D.new
    line.points = [Godot::Vector2.new(1, 2), Godot::Vector2.new(3, 4)]
    raise "packed array" unless line.points[1].x == 3
    raise "typed object list" unless get_tree.root.get_children.include?(self)
    mesh.queue_free
    line.queue_free
  end

  def detached_branch
    branch = Godot::Node.new
    add_child(branch)
    child = Godot::Camera3D.new
    branch.add_child(child)
    sibling = Godot::Node2D.new
    sibling.name = "Sibling"
    branch.add_child(sibling)
    sibling.set_script("res://player.rb")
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
      raise "sibling attachment" unless parent.get_node("Sibling").is_a?(Player)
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
