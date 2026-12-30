require "digest"
require_relative "support"
require_relative "../build"

class PackageCheck
  include Checks

  WINDOWS = Gem.win_platform?
  PLATFORM = Spinel::Platform.current
  ADDON = "addons/godot_spinel"
  ZIP = Pathname("build/godot-spinel-#{Spinel::VERSION}-#{PLATFORM.name}.zip").expand_path

  def initialize(root)
    @root = root
    @godot = output("mise", "which", "godot")
    @mise = ENV.fetch("PATH").split(File::PATH_SEPARATOR).map { File.join(it, WINDOWS ? "mise.exe" : "mise") }.find { File.executable?(it) }
    config = root / "config.toml"
    config.write("[tools]\nruby = '4.0.7'\nspinel = '2026.12.1'\n")
    path = WINDOWS ? [ENV.fetch("SystemRoot") + "/System32", ENV.fetch("SystemRoot")] : %w[/usr/bin /bin]
    @env = {
      "PATH" => [File.dirname(@mise), *path].join(File::PATH_SEPARATOR),
      "MISE_GLOBAL_CONFIG_FILE" => config.to_s, "MISE_OFFLINE" => "1",
      "MISE_EXEC_AUTO_INSTALL" => "0", "MISE_AUTO_INSTALL" => "0",
      "MISE_PROJECT_ROOT" => nil, "MISE_CONFIG_FILE" => nil, "SPINEL_SRC" => nil,
    }
  end

  def extract(project)
    project.mkpath
    command = WINDOWS ? ["tar.exe", "-xf", ZIP.to_s] : ["unzip", "-q", "-o", ZIP.to_s]
    system(*command, chdir: project, exception: true)
    addon = project / ADDON
    assert((addon / "sdk/.gdignore").file?)
    assert(addon.glob("**/{libgame.*,*.tscn,extension_api.json,*.o}").all? { it.basename.to_s == "module_gc.o" })
    assert((addon / "spinel.gdextension").read.scan(/^\w+\.editor\.#{PLATFORM.arch}/).size == 1)
    addon
  end

  def godot(project, *args, expect: "PASS:", env: {})
    log, status = capture(@godot, "--headless", "--path", project, *args, chdir: project, env: @env.merge(env), timeout: 95)
    assert(status.success? && log.include?(expect) && !log.include?("ERROR:"), log)
    puts log.lines.grep(/PASS:|Play observed|Attach Script has Ruby|unsupported/)
    log
  end

  def project_config(project, script)
    probe = project / "addons/probe"
    probe.mkpath
    (probe / "plugin.cfg").write("[plugin]\nname=\"Probe\"\nscript=\"#{script}.gd\"\n")
    FileUtils.cp("tests/package/#{script}.gd", probe)
    plugins = ["res://addons/probe/plugin.cfg"]
    plugins.unshift("res://#{ADDON}/plugin.cfg") if script == "editor"
    (project / "project.godot").write(<<~CONFIG)
      config_version=5
      [application]
      config/name="Package test"
      #{'run/main_scene="res://main.tscn"' if (project / "main.tscn").file?}
      [editor_plugins]
      enabled=PackedStringArray(#{plugins.map(&:inspect).join(", ")})
      [editor]
      run/main_run_args="--headless"
    CONFIG
  end

  def scripts(project)
    (project / "lib/nested").mkpath
    (project / "lib/nested/helper.rb").write("module Helper\n  def self.value\n    5\n  end\nend\n")
    (project / "café player.rb").write(<<~RUBY)
      require_relative "lib/nested/helper"
      class Player < Godot::Node2D
        export :speed, default: 1
        def _ready
          self.position = Godot::Vector2.new((speed + Helper.value).to_f, 0.0)
        end
      end
    RUBY
    (project / "main.tscn").write(<<~SCENE)
      [gd_scene load_steps=3 format=3]
      [ext_resource type="Script" path="res://café player.rb" id="1"]
      [ext_resource type="Script" path="res://observe.gd" id="2"]
      [node name="Player" type="Node2D"]
      script = ExtResource("1")
      speed = 37
      [node name="Observe" type="Node" parent="."]
      script = ExtResource("2")
    SCENE
    (project / "observe.gd").write(<<~GDSCRIPT)
      extends Node
      func _process(_delta: float) -> void:
          var value := int(get_parent().position.x)
          FileAccess.open("res://.godot/result-" + str(value), FileAccess.WRITE).store_line(str(OS.get_process_id()))
          set_process(false)
    GDSCRIPT
  end

  def main
    assert(File.read("#{ZIP}.sha256").split.first == Digest::SHA256.file(ZIP).hexdigest)
    project = @root / "First café"
    addon = extract(project)
    host = addon / PLATFORM.bridge
    original = Digest::SHA256.file(host).hexdigest
    cache = project / ".godot/spinel"
    game = cache / "libgame.#{PLATFORM.suffix}"
    project_config(project, "editor")
    godot(project, "--editor", "--", "--first", expect: "Attach Script has Ruby:")
    assert(!game.exist?)
    godot(project, "--editor")
    project_config(project, "build")
    missing = @root / "missing"
    godot(project, "--editor", env: {"MISE_DATA_DIR" => missing.to_s, "EXPECT_ERROR" => "ruby@4.1.0"})
    assert(!game.exist? && missing.glob("installs/**/*").empty?)
    # Only the where check should run, even with an apparent Ruby install.
    (missing / "installs/ruby/4.1.0/bin").mkpath
    godot(project, "--editor", env: {"MISE_DATA_DIR" => missing.to_s, "EXPECT_ERROR" => "spinel@2026.12.22.1"})
    assert(!game.exist? && !(missing / "installs/spinel").exist?)
    godot(project, "--editor", env: {"TEST_MISE" => @mise})
    assert(game.file?)
    scripts(project)
    project_config(project, "editor")
    play = godot(project, "--editor", "--", "--play")
    assert(!play.include?("compiling saved Ruby changes"), play) if WINDOWS
    check_export(project)
    assert((project / ".godot/result-42").read != (project / ".godot/result-49").read)
    previous = game.binread
    project_config(project, "build")
    player = project / "café player.rb"
    source = player.read
    player.write(source.sub("self.position =", "self.position = )"))
    godot(project, "--editor", env: {"EXPECT_ERROR" => "player.rb:"})
    assert(game.binread == previous)
    player.write(source)
    godot(project, "--editor")
    manifest = addon / "sdk/manifest.json"
    key = (cache / "cache.key").read
    manifest.write(JSON.generate(JSON.load_file(manifest).merge("version" => "older")))
    godot(project, "--editor")
    assert((cache / "cache.key").read != key)
    extract(project)
    godot(project, "--editor")
    assert((cache / "cache.key").read == key)
    FileUtils.remove_entry(cache)
    godot(project, "--editor")
    assert(game.file? && Digest::SHA256.file(host).hexdigest == original)
    platformer
  end

  def check_export(project)
    (project / "export_presets.cfg").write(<<~CFG)
      [preset.0]
      name="Preview"
      platform="#{{"windows" => "Windows Desktop", "macos" => "macOS", "linux" => "Linux"}.fetch(PLATFORM.host)}"
      export_filter="all_resources"
      include_filter=""
      exclude_filter=""
      [preset.0.options]
      binary_format/architecture="#{PLATFORM.arch}"
    CFG
    godot(project, "--export-pack", "Preview", @root / "test.pck", expect: "exports are unsupported")
  end

  def platformer
    project = @root / "Second project"
    copy_tree("demo", project, %w[.godot addons])
    extract(project)
    FileUtils.cp(%w[tests/fixtures/check_platformer.gd tests/fixtures/signal_probe.rb], project)
    project_config(project, "build")
    godot(project, "--editor")
    godot(project, "--fixed-fps", "60", "--script", "check_platformer.gd")
  end
end

Project.temporary_project { PackageCheck.new(it).main }
