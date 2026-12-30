class NativeCamera < Godot::Camera3D
  def make_current
    @calls = (@calls || 0) + 1
    super
  end

  def calls
    @calls
  end
end
