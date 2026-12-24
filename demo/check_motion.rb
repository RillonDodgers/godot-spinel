class CheckMotion < Godot::SceneTree
  def initialize
    @elapsed = 0.0
  end

  def _initialize
    unless add_scene("res://player.tscn", "Player")
      quit(1)
      return
    end
    @player = get_node_2d("Player")
    @player.position = Godot::Vector2.new(10.0, 25.0)
    snapshot = @player.position
    snapshot.x = 0.0
    @player.rotation = 0.25
    @player.rotate(-0.25)
    origin = @player.to_global(Godot::Vector2.new(0.0, 0.0))
    unless origin.x == 10.0 && @player.rotation.abs < 0.001
      puts "FAIL: Vector2 copy or transform"
      quit(1)
    end
    GC.start
  end

  def _process(delta)
    # SceneTree runs before its nodes. The last frame can cross one second.
    if @elapsed >= 0.999999
      point = @player.position
      expected = 10.0 + 120.0 * @elapsed
      if (point.x - expected).abs < 0.001 && (point.y - 25.0).abs < 0.001
        puts "PASS: position (#{point.x}, #{point.y}) after #{@elapsed}s"
        quit(0)
      else
        puts "FAIL: expected x=#{expected}, position (#{point.x}, #{point.y}) after #{@elapsed}s"
        quit(1)
      end
      return
    end
    @elapsed += delta
  end
end
