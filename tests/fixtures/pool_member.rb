class PoolMember < Godot::Node
  def keep_branch(branch)
    @root = branch
    @self_reference = self
  end
end
