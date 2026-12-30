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

  def compare_clean(root, script)
    names = %w[compiled.rb entry.rb scripts.inc export_rules.inc game.c game.h bindings.rb bindings.inc bindings.rbs spinel.rbs]
    incremental = names.to_h { |name| [name, (root / "build" / name).binread] }
    run(root / "demo", "--script", script)
    system(*DRIVER, "clean", chdir: root, exception: true)
    build(root, "Clean comparison")
    incremental.each { |name, content| assert((root / "build" / name).binread == content, name) }
    run(root / "demo", "--script", script)
  end
end

$stdout.sync = true
