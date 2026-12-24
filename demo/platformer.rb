class Platformer < Godot::Node2D
  def initialize
	@sections = {}
	@collected = {}
	@center = -1
	@displayed = 0
  end

  def _ready
	@player = get_node_2d("Player")
	stream(0)
  end

  def _physics_process(delta)
	center = (@player.position.x / 1280.0).to_i
	stream(center) if center != @center
	if @displayed != @collected.length
	  @displayed = @collected.length
	  get_node("HUD/Score").text = @displayed.to_s
	end
  end

  def collect(key)
	@collected[key] = true
  end

  def stream(center)
	# Keep two sections ahead and behind, even across large teleports.
	if @center >= 0
	  (@center - 2).upto(@center + 2) do |index|
		if @sections[index] && (index - center).abs > 2
		  @sections[index].queue_free
		  @sections.delete(index)
		end
	  end
	end
	(center - 2).upto(center + 2) do |index|
	  build_section(index) if index >= 0 && !@sections[index]
	end
	@center = center
  end

  def build_section(index)
	section = spawn_scene("res://section.tscn", "Section#{index}", index * 1280.0, 0.0)
	@sections[index] = section
	# Deterministic offsets keep the same route when the player backtracks.
	seed = (index * 7919) % 101
	4.times do |step|
	  x = 340 + step * 250 + (seed * (step + 1)) % 31
	  height = 108 + (seed * (step + 3)) % 24
	  # Vary the route, with adjacent rises below the player's jump height.
	  if seed % 3 == 0
		height += 102 if step == 1 || step == 3
		height += 204 if step == 2
	  elsif seed % 3 == 1
		height += 102 if step == 1 || step == 2
	  else
		height += 102 if step == 2
		height += 204 if step == 3
	  end
	  y = 540 - height
	  section.spawn_scene("res://platform.tscn", "Platform#{step}", x, y)
	  unless @collected[index * 1280 + x]
		section.spawn_scene("res://coin.tscn", "Coin#{step}", x, y - 44)
	  end
	end
	section.spawn_scene("res://hazard.tscn", "Hazard", 800 + seed, 520)
  end
end
