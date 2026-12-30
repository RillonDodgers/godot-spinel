require_relative "../tools/project"

module Checks
  include Project

  def assert(condition, message = "Assertion failed")
    raise message.to_s unless condition
  end

  def run(project, *args, fps: 60, display: false)
    driver = display ? %w[--resolution 160x100] : ["--headless"]
    log, status = capture("mise", "exec", "--", "godot", *driver, "--path", project, "--fixed-fps", fps.to_s, "--quit-after", "1800", *args, timeout: 60)
    assert(status.success? && !log.include?("ERROR:") && log.include?("PASS:"), log)
    puts log.lines.find { it.include?("PASS:") }
  end

  def game_cache(root)
    root / (RUBY_PLATFORM.include?("darwin") ? "build" : "demo/.godot/spinel")
  end

  def gameplay(project)
    RUBY_PLATFORM.include?("darwin") ? project / "addons/godot_spinel/libgame.dylib" : project / ".godot/spinel/libgame.so"
  end

  def bridge(project)
    addon = project / "addons/godot_spinel"
    addon / (RUBY_PLATFORM.include?("darwin") ? "libspinel.dylib" : "bin/linux-x86_64/libspinel.so")
  end

  def compare_clean(root, script)
    files = %w[compiled.rb entry.rb scripts.inc game.c game.h].map { game_cache(root) / it }
    files += %w[export_rules.inc bindings.rb bindings.inc bindings.rbs spinel.rbs].map { root / "build" / it }
    incremental = files.to_h { |path| [path, path.binread] }
    run(root / "demo", "--script", script)
    system(*DRIVER, "clean", chdir: root, exception: true)
    build(root, "Clean comparison")
    incremental.each { |path, content| assert(path.binread == content, path) }
    run(root / "demo", "--script", script)
  end
end

$stdout.sync = true
