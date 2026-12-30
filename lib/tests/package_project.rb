require "digest"
require_relative "../project"

# An installation isolated from the checkout and the user's mise configuration.
class PackageProject
  ADDON = "addons/godot_spinel"
  EXPORT_PLATFORMS = { "windows" => "Windows Desktop", "macos" => "macOS", "linux" => "Linux" }

  attr_reader :path, :mise

  def initialize(path, archive:, platform:)
    @path = path
    @archive = archive.to_s
    @platform = platform
    @godot = Command.output("mise", "which", "godot")
    @mise = Command.which(windows? ? "mise.exe" : "mise")
    @env = offline_environment
  end

  def extract
    path.mkpath
    command = windows? ? ["tar.exe", "-xf", @archive] : ["unzip", "-q", "-o", @archive]
    Command.run(*command, chdir: path)
  end

  def addon
    path / ADDON
  end

  def cache
    path / ".godot/spinel"
  end

  def game
    cache / "libgame.#{@platform.suffix}"
  end

  def bridge_digest
    Digest::SHA256.file(addon / @platform.bridge).hexdigest
  end

  def capture(*args, env: {})
    Command.capture(@godot, "--headless", "--path", path, *args,
                    chdir: path, env: @env.merge(env), timeout: 95)
  end

  def use_probe(script)
    probe = path / "addons/probe"
    probe.mkpath
    (probe / "plugin.cfg").write("[plugin]\nname=\"Probe\"\nscript=\"#{script}.gd\"\n")
    FileUtils.cp("tests/package/#{script}.gd", probe)
    plugins = ["res://addons/probe/plugin.cfg"]
    plugins.unshift("res://#{ADDON}/plugin.cfg") if script == "editor"
    (path / "project.godot").write(<<~CONFIG)
      config_version=5
      [application]
      config/name="Package test"
      #{'run/main_scene="res://main.tscn"' if (path / "main.tscn").file?}
      [editor_plugins]
      enabled=PackedStringArray(#{plugins.map(&:inspect).join(", ")})
      [editor]
      run/main_run_args="--headless"
    CONFIG
  end

  def install_game
    Project.copy_tree("tests/package/game", path)
    # A checkout may normalize the accent differently from the path in main.tscn.
    (path / "player.rb").rename(player)
  end

  def player
    path / "café player.rb"
  end

  def write_export_preset
    (path / "export_presets.cfg").write(<<~CFG)
      [preset.0]
      name="Preview"
      platform="#{EXPORT_PLATFORMS.fetch(@platform.host)}"
      export_filter="all_resources"
      include_filter=""
      exclude_filter=""
      [preset.0.options]
      binary_format/architecture="#{@platform.arch}"
    CFG
  end

  private

  def windows?
    @platform.host == "windows"
  end

  def offline_environment
    # The installed SDK must honor its own pins even with conflicting defaults.
    config = path.parent / "config.toml"
    config.write("[tools]\nruby = '4.0.7'\nspinel = '2026.12.1'\n")
    system_paths = windows? ? [ENV.fetch("SystemRoot") + "/System32", ENV.fetch("SystemRoot")] : %w[/usr/bin /bin]
    {
      "PATH" => [File.dirname(mise), *system_paths].join(File::PATH_SEPARATOR),
      "MISE_GLOBAL_CONFIG_FILE" => config.to_s,
      "MISE_OFFLINE" => "1",
      "MISE_EXEC_AUTO_INSTALL" => "0",
      "MISE_AUTO_INSTALL" => "0",
      "MISE_PROJECT_ROOT" => nil,
      "MISE_CONFIG_FILE" => nil,
      "SPINEL_SRC" => nil,
    }
  end
end
