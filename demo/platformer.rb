require_relative "lib/inventory"

class Platformer < Godot::Node2D
  export :platform_spacing, default: 250
  export :platform_height, default: 108
  export :platforms_per_section, default: 4
  export :spawn_ingots, default: true
  export :score_prefix, default: ""

  def initialize
    @inventory = Inventory.new
    @metals = ["Iron", "Copper", "Gold"]
    @sections = {}
    @collected = {}
    @center = -1
    @score = 0
    @displayed = -1
  end

  def _ready
    @player = get_node_2d("Player")
    stream(0)
  end

  def _physics_process(delta)
    center = (@player.position.x / 1280.0).to_i
    stream(center) if center != @center
    if @displayed != @score
      @displayed = @score
      get_label("HUD/Score").set_text(score_prefix + @score.to_s)
    end
  end

  def collect(key, value)
    return if @collected[key]
    @collected[key] = true
    @score += value
  end

  def collect_ingot(key, metal)
    return if @collected[key]
    @collected[key] = true
    @inventory.add(metal)
    get_label("HUD/Inventory/#{metal}").set_text(@inventory.count(metal).to_s)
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
    # Keep platform centers inside their section and prevent duplicate coin keys.
    count = platforms_per_section.clamp(0, 6)
    max_spacing = count > 1 ? 825 / (count - 1) : 825
    spacing = platform_spacing.clamp(164, max_spacing)
    count.times do |step|
      x = 340 + step * spacing + (seed * (step + 1)) % 31
      height = platform_height.clamp(60, 220) + (seed * (step + 3)) % 24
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
      next unless spawn_ingots
      key = "ingot:#{index}:#{step}"
      unless @collected[key]
        metal = @metals[(index * count + step) % @metals.length]
        ingot = section.spawn_scene("res://ingot.tscn", "Ingot#{step}", x + 54, y - 36)
        ingot.configure(key, metal, get_node_2d("HUD/Inventory/#{metal}Slot/Icon").modulate)
      end
    end
    section.spawn_scene("res://hazard.tscn", "Hazard", 800 + seed, 520)
  end
end
