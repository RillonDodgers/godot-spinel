class Ingot < Godot::Area2D
  def configure(key, metal, frame)
    get_sprite_2d("Icon").frame = frame
    body_entered.connect do |body|
      if body.is_a?(PlatformPlayer)
        get_node_2d("../..").collect_ingot(key, metal)
        queue_free
      end
    end
  end
end
