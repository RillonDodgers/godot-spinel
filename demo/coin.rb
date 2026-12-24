class Coin < Godot::Area2D
  export :coin_value, default: 1

  def _ready
	body_entered.connect do |body|
	  if body.ruby_script.is_a?(PlatformPlayer)
		get_node_2d("../..").ruby_script.collect(global_position.x.to_i, coin_value)
		queue_free
	  end
	end
  end
end
