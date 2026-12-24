class Check < Godot::SceneTree
  def initialize
    @step = 0
    @seconds = 0.0
  end

  def _initialize
    unless add_scene("res://main.tscn", "First") && add_scene("res://main.tscn", "Second")
      puts "FAIL: Could not load the main scene"
      quit(1)
      return
    end
    @second = get_node("Second")
    @first_label = get_node("First/Label")
    @second_label = get_node("Second/Label")
  end

  def _process(delta)
    # SceneTree processes before its nodes. Inspect the previous frame.
    @step += 1
    if @step > 8 && @seconds >= 1.05
      expected = "Frame #{@step - 1} · #{@seconds.to_i}s"
      unless @first_label.text.include?(expected)
        puts "FAIL: Expected #{expected}, got #{@first_label.text}"
        quit(1)
        return
      end
      puts "PASS: independent counters, detach, GC and delta: #{expected}"
      quit(0)
      return
    end
    @seconds += delta
    case @step
    when 1
      counter = get_control("Second")
      counter.custom_minimum_size = Godot::Vector2.new(240.0, 120.0)
      counter.set_size(Godot::Vector2.new(320.0, 180.0))
      unless counter.is_a?(Main) && counter.equal?(get_control("Second")) &&
             counter.custom_minimum_size.x == 240.0 && counter.get_size.y == 180.0
        puts "FAIL: counter identity or Control sizing"
        quit(1)
        return
      end
      @second.set_process(false)
      unless @second.class_name == "Control" && @second.script_path == "res://main.rb"
        puts "FAIL: Expected a Control with main.rb attached"
        quit(1)
        return
      end
    when 4
      unless @first_label.text.include?("Frame 3 ·") && @second_label.text == "Hello from Ruby!"
        puts "FAIL: Expected only the first counter to advance: #{@first_label.text} / #{@second_label.text}"
        quit(1)
        return
      end
      GC.start
      @second.set_process(true)
    when 6
      unless @first_label.text.include?("Frame 5 ·") && @second_label.text.include?("Frame 2 ·")
        puts "FAIL: Counters are not independent: #{@first_label.text} / #{@second_label.text}"
        quit(1)
        return
      end
      @second.set_script("")
      unless Game.instance_count == 2
        puts "FAIL: Detached Ruby instance was retained"
        quit(1)
        return
      end
      GC.start
      @second.set_script("res://main.rb")
    when 8
      unless @first_label.text.include?("Frame 7 ·") && @second_label.text.include?("Frame 2 ·")
        puts "FAIL: Reattaching did not reset the second counter: #{@second_label.text}"
        quit(1)
        return
      end
      GC.start
    end
  end
end
