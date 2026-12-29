# Jump between non-overlapping windows so every section must be rebuilt.
class CheckStream < Godot::SceneTree
  def _initialize
    unless add_scene("res://platformer.tscn", "World")
      quit(1)
      return
    end
    @world = get_node_2d("World")
    @player = get_node_2d("World/Player")
    @score = get_node("World/HUD/Score")
    @tick = 0
    @round = 0
  end

  def _process(delta)
    @tick += 1
    case @tick
    when 1
      @index = @round == 100 ? 5 : 5 + @round * 5
      @player.position = Godot::Vector2.new(@index * 1280.0 + 144.0, 510.0)
    when 4
      GC.start
      if @round < 100
        coin = get_node_2d("World/Section#{@index}/Coin0")
        @player.position = coin.global_position
      else
        unless get_node("World/Section5/Coin0").class_name == ""
          puts "FAIL: collected coin returned"
          quit(1)
          return
        end
        @world.queue_free
      end
    when 10
      if @round == 100
        GC.start
        if Game.instance_count == 1 && $node_scripts.length == 0
          puts "PASS: 100 collections after GC, 500 streamed sections, backtracking and teardown"
          quit(0)
        else
          puts "FAIL: attachments remained after teardown: #{Game.instance_count}, #{$node_scripts.length}"
          quit(1)
        end
        return
      end
      # Tree, world, player and five groups of four coins + four ingots + one hazard, minus one coin.
      unless Game.instance_count == 47 && $node_scripts.length == 46 && @score.text == (@round + 1).to_s
        puts "FAIL: round #{@round}, attachments #{Game.instance_count}, nodes #{$node_scripts.length}, score #{@score.text}"
        quit(1)
        return
      end
      @round += 1
      @tick = 0
    end
  end
end
