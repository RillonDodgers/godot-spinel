require_relative "support"

class ReloadSession
  include Checks

  def initialize(root, editor)
    @root, @editor = root, editor
    project = root / "demo"
    @state = project / ".godot"
    @player = project / "platform_player.rb"
    @original = @player.read
    @helper = project / "lib/movement.rb"
    @library = (project / "addons/godot_spinel").glob("libgame.*").first
    @host = @library.dirname / ("libspinel" + @library.extname)
    @stamp = @host.mtime
    @rows, @latencies = [], []
  end

  def main
    report = @state / "report"
    wait(20) { report.exist? }
    report.open do |stream|
      @stream = stream
      # PID, scene ID, physics tick, default, horizontal and vertical velocity, x, gap.
      until_row { it[2] == 20 }
      @pid = @rows.first[0]
      assert(@rows.last[3, 2] == [360, 360])
      faster = @original.gsub("* speed", "* speed * 1.5")
      edit("Movement", @player, faster, 360, 540)
      higher = faster.gsub("-jump_force", "-jump_force * 1.25")
      edit("Jump", @player, higher, 360, 540, 950)
      edit("Default", @player, higher.gsub("360.0", "400.0"), 400, 600, 950)
      edit("Use helper", @player, @original.gsub("* speed", "* Movement.distance(1.0)"), 360, 120)
      edit("Helper only", @helper, @helper.read.gsub("120.0", "200.0"), 360, 200)
      check_failed_build
      check_rapid_saves
      12.times do |i|
        value = 350 + i
        edit("Repeat #{i}", @player, @original.gsub("360.0", "#{value}.0"), value, value)
      end
      edit("Godot editor save", @state / "save", faster, 360, 540)
    end
    verify_session
  end

  def check_failed_build
    previous = @library.binread
    old = @rows.last
    @player.write(@original.gsub("motion = velocity", "motion = )"))
    error = @state / "error"
    wait { error.exist? }
    assert(error.read.include?("platform_player.rb:"))
    until_row { it[2] >= old[2] + 60 }
    row = @rows.last
    assert(row[1] == old[1] && row[6] != old[6] && row[4] == 200)
    assert(@library.binread == previous)
    edit("Recovery", @player, @original, 360, 360)
  end

  def check_rapid_saves
    flags = @root / "build/flags"
    before = flags.mtime
    @player.write(@original.gsub("360.0", "500.0"))
    wait { flags.exist? && flags.mtime != before }
    (501..505).each do |value|
      @player.write(@original.gsub("360.0", "#{value}.0"))
      sleep 0.015
    end
    edit("Latest save", @player, @original.gsub("360.0", "510.0"), 510, 510)
  end

  def verify_session
    assert(@rows.map(&:first).uniq == [@pid])
    assert(@rows.map { it[1] }.uniq.size == @latencies.size + 1)
    assert(@host.mtime == @stamp)
    assert(@host.dirname.glob(".spinel-*").empty?)
    ordinary = (@latencies.first(6) + @latencies.drop(7)).sort
    middle = ordinary.size / 2
    median = (ordinary[middle] + ordinary[(ordinary.size - 1) / 2]) / 2.0
    gap = @rows.drop(1).map { it[7] }.max
    puts format("Results: %d reloads, PID %d, median %.0f ms, max %.0f ms, longest physics gap %s ms", @latencies.size, @pid, median, ordinary.max, gap)
  end

  def edit(label, path, content, speed, velocity, jump = 760)
    old = @rows.last[1]
    start = @rows.size
    saved = clock
    path.write(content)
    until_row { it[1] != old }
    elapsed = (clock - saved) * 1000
    @latencies << elapsed
    moving = @rows[start...-1]
    assert(moving.size >= 10 && moving.map { it[6] }.uniq.size > 5)
    scene = @rows.last[1]
    until_row { it[2] == 20 }
    assert(@rows.last(20).all? { it[1] == scene })
    assert(@rows.last[3, 2] == [speed, velocity], @rows.last)
    assert((@rows.last(20).map { it[5] }.min + jump).abs < 2, @rows.last(6))
    rss = output("ps", "-o", "rss=", "-p", @pid.to_s).to_i
    puts format("%s: %.0f ms, %d old physics ticks, %d KiB", label, elapsed, moving.size, rss)
  end

  def until_row
    wait do
      while (line = @stream.gets)
        row = JSON.parse(line)
        @rows << row
        return if yield row
      end
      false
    end
  end

  def wait(timeout = 8)
    deadline = clock + timeout
    until yield
      assert(@editor.alive? && clock < deadline, @rows.last(2))
      sleep 0.005
    end
  end
end

include Checks
temporary_project do |root|
  project = copy_project(root, fixtures: true)
  addon = project / "addons/godot_spinel"
  FileUtils.cp(%w[tests/reload/observe.gd tests/reload/editor.gd], addon)
  config = addon / "plugin.cfg"
  config.write(config.read.gsub("plugin.gd", "editor.gd"))
  (project / "project.godot").open("a") do |file|
    file.puts <<~CONFIG

                [autoload]
                Observer="*res://addons/godot_spinel/observe.gd"

                [editor]
                run/main_run_args="--headless"
              CONFIG
  end
  build(root, "Initial")
  log = root / "editor.log"
  editor = Process.detach(spawn("mise", "exec", "--", "godot", "--headless", "--editor", "--path", project.to_s, out: log.to_s, err: [:child, :out]))
  begin
    ReloadSession.new(root, editor).main
  ensure
    FileUtils.touch(project / ".godot/stop")
    Process.kill("KILL", editor.pid) unless editor.join(10)
    editor.join
    text = log.read
    puts text.lines.grep(/Spinel:|ERROR/)
  end
  assert(editor.value.success? && !text.include?("ERROR:"))
  assert(text.include?("discarded superseded build"))
  assert(text.scan("loaded generation").size == 20)
  puts "PASS: automatic reload, failed build recovery, latest save, signals and GC"
end
