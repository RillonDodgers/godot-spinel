require "digest"
require_relative "../../lib/tests/integration_test"
require_relative "../../lib/tests/build_helpers"

class MacExportTest < IntegrationTest
  include BuildHelpers

  def setup
    super
    @destination = Pathname(Dir.mktmpdir)
    @project = copy_project(root)
    @addon = @project / "addons/godot_spinel"
    @app = root / "Release.app"
    @args = ["--export-release", "macOS", @app]
    @coin = @project / "coin.rb"
  end

  def teardown
    FileUtils.remove_entry(@destination) if @destination
    super
  end

  def test_editor_export_and_relocated_release_survive_failed_rebuilds
    build("Start from an editor build")
    development_game = (@addon / "libgame.dylib").binread
    check_editor_export
    changed = export_instrumented_game
    assert_equal development_game, (@addon / "libgame.dylib").binread
    check_failed_export_and_recovery(changed)
    check_relocated_game
  end

  private

  def export_instrumented_game
    instrument
    changed = @coin.read.gsub(", coin_value)", ", coin_value * 3)")
    @coin.write(changed)
    godot(*@args)
    assert_equal "optimized", (root / "build/export-linked-mode").read
    inspect_app(@app)
    changed
  end

  def check_failed_export_and_recovery(changed)
    previous = fingerprint
    @coin.write(changed + "\ndef broken(\n")
    godot(*@args, failure: true)
    assert_equal previous, fingerprint
    launch(@app, gameplay: true)
    @coin.write(changed.gsub("coin_value * 3", "coin_value + 14"))
    godot(*@args)
    game = Pathname("Contents/Frameworks/libgame.dylib")
    refute_equal previous.fetch(game), Digest::SHA256.file(@app / game).digest
  end

  def check_relocated_game
    moved = @destination / "Moved Platformer.app"
    @app.rename(moved)
    @project.rename(root / "offline")
    inspect_app(moved)
    launch(moved, gameplay: true)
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
    (root / "Editor.app").rename(editor)
    inspect_app(editor)
    refute_includes (editor / "Contents/Frameworks/libgame.dylib").binread, "signal_probe.rb"
    launch(editor)
  end

  def godot(*args, failure: false)
    start = clock
    log, status = Command.capture("mise", "exec", "--", "godot", "--headless", "--path", @project, *args, timeout: 180)
    if failure
      refute status.success?, log
      assert_includes log, "Spinel export build failed", log
      assert_includes log, "demo/coin.rb:", log
      return
    end
    assert status.success?, log
    refute_includes log, "ERROR:", log
    assert_includes log, "optimized gameplay ready", log
    puts format("%s %.2fs %s", args.first, clock - start, log.lines.find { it.include?("optimized gameplay") })
    assert(log.include?("PASS: editor export"), log) if args.include?("--editor")
  end

  def inspect_app(app)
    Command.run("codesign", "--verify", "--deep", "--strict", app.to_s)
    contents = app / "Contents"
    libraries = contents.glob("Frameworks/*.dylib")
    assert_equal %w[libgame.dylib libspinel.dylib], libraries.map { it.basename.to_s }.sort
    (libraries + (contents / "MacOS").children).each { assert_standalone_binary(it) }
    assert_compiled_pack(contents.glob("Resources/*.pck").first)
    puts format("%s: %.2f MiB", app.basename, contents.glob("**/*").select(&:file?).sum(&:size).fdiv(2 ** 20))
  end

  def assert_standalone_binary(binary)
    assert_equal "arm64", Command.output("lipo", "-archs", binary)
    dependencies = Command.output("otool", "-L", binary).lines.drop(1)
    dependencies.each do |line|
      assert line.strip.start_with?("/usr/lib/", "/System/Library/", "@loader_path/"), line
    end
    case binary.basename.to_s
    when "libgame.dylib"
      assert dependencies.any? { it.include?("@loader_path/libspinel.dylib") }
      refute_includes binary.binread, "res://check.rb"
    when "libspinel.dylib"
      refute_includes binary.binread, "reload_gameplay"
    end
  end

  def assert_compiled_pack(path)
    pack = path.binread
    assert_includes pack, "# AOT"
    ["class PlatformPlayer", "class Coin", "development.gd", "plugin.gd", "check_platformer.gd"].each do |source|
      refute_includes pack, source
    end
  end

  def launch(app, gameplay: false)
    start = clock
    binary = (app / "Contents/MacOS").children.first
    env = { "HOME" => app.dirname.to_s, "PATH" => "/nonexistent" }
    log, status = Command.capture(binary, "--headless", "--fixed-fps", "60", "--quit-after", "600", "--verbose",
                                  chdir: app.dirname, unsetenv_others: true, timeout: 30, env:)
    assert status.success?, log
    refute_includes log, "ERROR:", log
    refute_includes log, "Ruby error", log
    assert_includes log, "res://coin.rb", log
    assert_includes log, "res://hazard.rb", log
    refute_includes log, "Spinel:", log
    assert_includes log, "PASS: jump", log if gameplay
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
