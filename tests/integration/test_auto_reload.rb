require_relative "../../lib/tests/integration_test"
require_relative "../../lib/tests/build_helpers"
require_relative "../../lib/editor_session"

class AutoReloadTest < IntegrationTest
  include BuildHelpers

  # Field order is the wire format written by tests/reload/observe.gd.
  Observation = Data.define(:pid, :scene_id, :tick, :speed, :velocity_x, :velocity_y, :position_x, :gap)

  def test_reload_recovers_from_errors_and_uses_latest_save
    project = copy_project(root, fixtures: true)
    install_observer(project)
    build("Initial")
    prepare_session(project)
    log = root / "editor.log"
    @editor = EditorSession.new(project, log:)
    status = @editor.run { exercise_reload_session }
    text = log.read

    assert status.success?, text
    refute_includes text, "ERROR:", text
    assert_includes text, "discarded superseded build", text
    assert_equal 20, text.scan("loaded generation").size, text
  ensure
    puts log.read.lines.grep(/Spinel:|ERROR/) if log&.file?
  end

  private

  def install_observer(project)
    addon = project / "addons/godot_spinel"
    FileUtils.cp(%w[tests/reload/observe.gd tests/reload/editor.gd], addon)
    config = addon / "plugin.cfg"
    config.write(config.read.gsub("development.gd", "editor.gd"))
    (project / "project.godot").open("a") do |file|
      file.puts <<~CONFIG

                  [autoload]
                  Observer="*res://addons/godot_spinel/observe.gd"

                  [editor]
                  run/main_run_args="--headless"
                CONFIG
    end
  end

  def prepare_session(project)
    @state = project / ".godot"
    @player = project / "platform_player.rb"
    @original = @player.read
    @helper = project / "lib/movement.rb"
    @library = gameplay(project)
    @host = bridge(project)
    @stamp = @host.mtime
    @rows = []
    @latencies = {}
  end

  def exercise_reload_session
    report = @state / "report"
    wait(20) { report.exist? }
    report.open do |stream|
      @stream = stream
      until_row { it.tick == 20 }
      @pid = @rows.first.pid
      assert_equal 360, @rows.last.speed
      assert_equal 360, @rows.last.velocity_x
      check_edits
    end
    verify_session
    report_timings
  end

  def check_edits
    faster = @original.gsub("* speed", "* speed * 1.5")
    edit("Movement", @player, faster, speed: 360, velocity: 540)
    higher = faster.gsub("-jump_force", "-jump_force * 1.25")
    edit("Jump", @player, higher, speed: 360, velocity: 540, jump: 950)
    edit("Default", @player, higher.gsub("360.0", "400.0"), speed: 400, velocity: 600, jump: 950)
    helper = @original.gsub("* speed", "* Movement.distance(1.0)")
    edit("Use helper", @player, helper, speed: 360, velocity: 120)
    edit("Helper only", @helper, @helper.read.gsub("120.0", "200.0"), speed: 360, velocity: 200)
    check_failed_build
    check_rapid_saves
    12.times do |i|
      value = 350 + i
      edit("Repeat #{i}", @player, @original.gsub("360.0", "#{value}.0"), speed: value, velocity: value)
    end
    edit("Godot editor save", @state / "save", faster, speed: 360, velocity: 540)
  end

  def check_failed_build
    previous = @library.binread
    old = @rows.last
    @player.write(@original.gsub("motion = velocity", "motion = )"))
    error = @state / "error"
    wait { error.exist? }
    assert_includes error.read, "platform_player.rb:"
    until_row { it.tick >= old.tick + 60 }
    row = @rows.last
    assert_equal old.scene_id, row.scene_id
    refute_equal old.position_x, row.position_x
    assert_equal 200, row.velocity_x
    assert_equal previous, @library.binread
    edit("Recovery", @player, @original, speed: 360, velocity: 360)
  end

  def check_rapid_saves
    flags = game_cache(root) / "flags"
    before = flags.mtime
    @player.write(@original.gsub("360.0", "500.0"))
    wait { flags.exist? && flags.mtime != before }
    (501..505).each do |value|
      @player.write(@original.gsub("360.0", "#{value}.0"))
      sleep 0.015
    end
    edit("Latest save", @player, @original.gsub("360.0", "510.0"), speed: 510, velocity: 510)
  end

  def verify_session
    assert_equal [@pid], @rows.map(&:pid).uniq
    assert_equal @latencies.size + 1, @rows.map(&:scene_id).uniq.size
    assert_equal @stamp, @host.mtime
    assert_empty @library.dirname.glob(".spinel-*")
  end

  def report_timings
    ordinary = @latencies.except("Latest save").values.sort
    middle = ordinary.size / 2
    median = (ordinary[middle] + ordinary[(ordinary.size - 1) / 2]) / 2.0
    gap = @rows.drop(1).map(&:gap).max
    puts format("Results: %d reloads, PID %d, median %.0f ms, max %.0f ms, longest physics gap %s ms", @latencies.size, @pid, median, ordinary.max, gap)
  end

  def edit(label, path, content, speed:, velocity:, jump: 760)
    old = @rows.last.scene_id
    start = @rows.size
    saved = clock
    path.write(content)
    until_row { it.scene_id != old }
    elapsed = (clock - saved) * 1000
    @latencies[label] = elapsed
    moving = @rows[start...-1]
    assert_operator moving.size, :>=, 10
    assert_operator moving.map(&:position_x).uniq.size, :>, 5
    assert_new_scene(speed:, velocity:, jump:)
    rss = Command.output("ps", "-o", "rss=", "-p", @pid.to_s).to_i
    puts format("%s: %.0f ms, %d old physics ticks, %d KiB", label, elapsed, moving.size, rss)
  end

  def assert_new_scene(speed:, velocity:, jump:)
    scene = @rows.last.scene_id
    until_row { it.tick == 20 }
    samples = @rows.last(20)
    assert_equal [scene], samples.map(&:scene_id).uniq
    assert_equal speed, samples.last.speed
    assert_equal velocity, samples.last.velocity_x
    assert_operator (samples.map(&:velocity_y).min + jump).abs, :<, 2, samples.last(6).inspect
  end

  def until_row
    wait do
      while (line = @stream.gets)
        row = Observation.new(*JSON.parse(line))
        @rows << row
        return if yield row
      end
      false
    end
  end

  def wait(timeout = 30)
    deadline = clock + timeout
    until yield
      flunk "Editor stopped or timed out. Last samples #{@rows.last(2).inspect}" unless @editor.alive? && clock < deadline
      sleep 0.005
    end
  end
end
