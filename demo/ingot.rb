class Ingot < Godot::Area2D
  def configure(key, metal, tint)
    get_node("Icon").modulate = tint
    body_entered.connect do |body|
      if body.is_a?(PlatformPlayer)
        get_node("../..").collect_ingot(key, metal)
        queue_free
      end
    end
  end
end
