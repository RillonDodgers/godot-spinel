require "digest"
require_relative "support"

class MacExportCheck
  include Checks

  def initialize(root, destination)
    @root, @destination = root, destination
    @project = copy_project(root)
    @addon = @project / "addons/godot_spinel"
    @app = root / "Release.app"
    @args = ["--export-release", "macOS", @app]
    @coin = @project / "coin.rb"
  end

  def main
    build(@root, "Start from an editor build")
    dev = (@addon / "libgame.dylib").binread
    check_editor_export
    instrument
    changed = @coin.read.gsub(", coin_value)", ", coin_value * 3)")
    @coin.write(changed)
    godot(*@args)
    assert((@root / "build/export-linked-mode").read == "optimized")
    assert((@addon / "libgame.dylib").binread == dev)
    inspect_app(@app)
    previous = fingerprint

    # Failed exports must preserve the working release.
    @coin.write(changed + "\ndef broken(\n")
    godot(*@args, failure: true)
    assert(fingerprint == previous)
    launch(@app, true)
    @coin.write(changed.gsub("coin_value * 3", "coin_value + 14"))
    godot(*@args)
    game = Pathname("Contents/Frameworks/libgame.dylib")
    assert(Digest::SHA256.file(@app / game).digest != previous.fetch(game))

    moved = @destination / "Moved Platformer.app"
    @app.rename(moved)
    @project.rename(@root / "offline")
    inspect_app(moved)
    launch(moved, true)
  end

  def check_editor_export
    config = @addon / "plugin.cfg"
    original = config.read
    FileUtils.cp("tests/standalone/editor.gd", @addon)
    config.write(original.gsub("development.gd", "editor.gd"))
    godot("--editor", "--fixed-fps", "60", "--quit-after", "1800")
    config.write(original)
    (@addon / "editor.gd").unlink
    editor = @destination / "Editor.app"
    (@root / "Editor.app").rename(editor)
    inspect_app(editor)
    assert(!(editor / "Contents/Frameworks/libgame.dylib").binread.include?("signal_probe.rb"))
    launch(editor)
  end

  def godot(*args, failure: false)
    start = clock
    log, status = capture("mise", "exec", "--", "godot", "--headless", "--path", @project, *args, timeout: 180)
    if failure
      assert(!status.success? && log.include?("Spinel export build failed") && log.include?("demo/coin.rb:"), log)
      return
    end
    assert(status.success? && !log.include?("ERROR:") && log.include?("optimized gameplay ready"), log)
    puts format("%s %.2fs %s", args.first, clock - start, log.lines.find { it.include?("optimized gameplay") })
    assert(log.include?("PASS: editor export"), log) if args.include?("--editor")
  end

  def inspect_app(app)
    system("codesign", "--verify", "--deep", "--strict", app.to_s, exception: true)
    contents = app / "Contents"
    libraries = contents.glob("Frameworks/*.dylib")
    assert(libraries.map { it.basename.to_s }.sort == %w[libgame.dylib libspinel.dylib])
    (libraries + (contents / "MacOS").children).each do |binary|
      assert(output("lipo", "-archs", binary) == "arm64")
      dependencies = output("otool", "-L", binary).lines.drop(1)
      dependencies.each { |line| assert(line.strip.start_with?("/usr/lib/", "/System/Library/", "@loader_path/"), line) }
      case binary.basename.to_s
      when "libgame.dylib"
        assert(dependencies.any? { it.include?("@loader_path/libspinel.dylib") })
        assert(!binary.binread.include?("res://check.rb"))
      when "libspinel.dylib"
        assert(!binary.binread.include?("reload_gameplay"))
      end
    end
    pack = contents.glob("Resources/*.pck").first.binread
    assert(pack.include?("# AOT"))
    ["class PlatformPlayer", "class Coin", "development.gd", "plugin.gd", "check_platformer.gd"].each { assert(!pack.include?(it), it) }
    puts format("%s: %.2f MiB", app.basename, contents.glob("**/*").select(&:file?).sum(&:size).fdiv(2 ** 20))
  end

  def launch(app, gameplay = false)
    start = clock
    binary = (app / "Contents/MacOS").children.first
    env = { "HOME" => app.dirname.to_s, "PATH" => "/nonexistent" }
    log, status = capture(binary, "--headless", "--fixed-fps", "60", "--quit-after", "600", "--verbose", chdir: app.dirname, unsetenv_others: true, timeout: 30, env: env)
    assert(status.success? && !log.include?("ERROR:") && !log.include?("Ruby error"), log)
    assert(log.include?("res://coin.rb") && log.include?("res://hazard.rb") && !log.include?("Spinel:"), log)
    assert(log.include?("PASS: jump"), log) if gameplay
    puts format("PASS: %s standalone run %.2fs", app.basename, clock - start)
  end

  def instrument
    # Release templates ignore --script. Install the driver as a temporary autoload.
    FileUtils.cp(FIXTURES / "signal_probe.rb", @project)
    driver = (FIXTURES / "check_platformer.gd").read
    driver = driver.gsub("extends SceneTree", "extends Node").gsub("_initialize()", "_ready()")
    driver = driver.gsub("quit(", "get_tree().quit(").gsub("await physics_frame", "await get_tree().physics_frame")
    driver = driver.gsub("load(\"res://platformer.tscn\").instantiate()\n    root.add_child(scene)", "get_tree().current_scene")
    (@project / "observer.gd").write(driver.gsub('score.text == "1"', 'score.text == "21"'))
    (@project / "project.godot").open("a") { it.write("\n[autoload]\nObserver=\"*res://observer.gd\"\n") }
    coin = @project / "coin.tscn"
    coin.write(coin.read.gsub('script = ExtResource("1")', "script = ExtResource(\"1\")\ncoin_value = 7"))
  end

  def fingerprint
    @app.glob("**/*", File::FNM_DOTMATCH).select(&:file?).to_h { [it.relative_path_from(@app), Digest::SHA256.file(it).digest] }
  end
end

Project.temporary_project do |source|
  Project.temporary_project { MacExportCheck.new(source, it).main }
end
