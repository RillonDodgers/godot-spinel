require_relative "../../lib/build/packaging"
require_relative "../../lib/tests/integration_test"
require_relative "../../lib/tests/package_project"

class PackageInstallationTest < IntegrationTest
  PLATFORM = Spinel::Platform.current
  ZIP = Pathname(Build::Packaging.new(PLATFORM).output)

  def test_checksum_matches_release_archive
    assert_equal Digest::SHA256.file(ZIP).hexdigest, File.read("#{ZIP}.sha256").split.first
  end

  def test_first_open_and_missing_tools_do_not_trigger_installs
    project = install
    first_open(project)
    refute_path_exists project.game
    assert_offline_run(project, "--editor")

    project.use_probe("build")
    missing = root / "missing"
    assert_missing_tool(project, missing, "ruby@4.1.0")
    assert_empty missing.glob("installs/**/*")

    # Only the where check should run, even with an apparent Ruby install.
    (missing / "installs/ruby/4.1.0/bin").mkpath
    assert_missing_tool(project, missing, "spinel@2026.12.22.1")
    refute_path_exists missing / "installs/spinel"

    assert_offline_run(project, "--editor", env: { "TEST_MISE" => project.mise })
    assert_path_exists project.game
  end

  def test_play_rebuilds_edits_and_preserves_last_good_library_on_failure
    project = install
    first_open(project)
    project.install_game
    project.use_probe("editor")
    play = assert_offline_run(project, "--editor", "--", "--play")
    refute_includes play, "compiling saved Ruby changes" if Gem.win_platform?
    project.write_export_preset
    assert_offline_run(project, "--export-pack", "Preview", root / "test.pck", expect: "exports are unsupported")
    refute_equal (project.path / ".godot/result-42").read, (project.path / ".godot/result-49").read

    previous = project.game.binread
    project.use_probe("build")
    player = project.player
    source = player.read
    player.write(source.sub("self.position =", "self.position = )"))
    assert_offline_run(project, "--editor", env: { "EXPECT_ERROR" => "player.rb:" })
    assert_equal previous, project.game.binread
    player.write(source)
    assert_offline_run(project, "--editor")
  end

  def test_sdk_upgrade_and_cache_removal_preserve_the_bridge
    project = install
    original = project.bridge_digest
    project.use_probe("build")
    assert_offline_run(project, "--editor")
    manifest = project.addon / "sdk/manifest.json"
    key = project.cache / "cache.key"
    initial_key = key.read
    manifest.write(JSON.generate(JSON.load_file(manifest).merge("version" => "older")))
    assert_offline_run(project, "--editor")
    refute_equal initial_key, key.read

    extract_and_check(project)
    assert_offline_run(project, "--editor")
    assert_equal initial_key, key.read
    FileUtils.remove_entry(project.cache)
    assert_offline_run(project, "--editor")
    assert_path_exists project.game
    assert_equal original, project.bridge_digest
  end

  def test_platformer_in_an_independent_project
    path = root / "Second project"
    copy_tree("demo", path, %w[.godot addons])
    project = install(path)
    FileUtils.cp(%w[tests/fixtures/check_platformer.gd tests/fixtures/signal_probe.rb], path)
    FileUtils.cp(%w[tests/fixtures/check_runtime.gd tests/fixtures/runtime_probe.rb tests/fixtures/native_camera.rb tests/fixtures/pool_member.rb], path)
    project.use_probe("build")
    assert_offline_run(project, "--editor")
    assert_offline_run(project, "--script", "check_runtime.gd")
    assert_offline_run(project, "--fixed-fps", "60", "--script", "check_platformer.gd")
  end

  private

  def install(path = root / "First café")
    project = PackageProject.new(path, archive: ZIP, platform: PLATFORM)
    extract_and_check(project)
    project
  end

  def extract_and_check(project)
    project.extract
    addon = project.addon
    assert_path_exists addon / "sdk/.gdignore"
    unexpected = addon.glob("**/{libgame.*,*.tscn,extension_api.json,*.o}")
    assert_empty unexpected.reject { it.basename.to_s == "module_gc.o" }
    assert_equal 1, (addon / "spinel.gdextension").read.scan(/^\w+\.editor\.#{PLATFORM.arch}/).size
  end

  def first_open(project)
    project.use_probe("editor")
    assert_offline_run(project, "--editor", "--", "--first", expect: "Attach Script has Ruby:")
  end

  def assert_missing_tool(project, directory, tool)
    assert_offline_run(project, "--editor", env: { "MISE_DATA_DIR" => directory.to_s, "EXPECT_ERROR" => tool })
    refute_path_exists project.game
  end

  def assert_offline_run(project, *args, expect: "PASS:", env: {})
    original = project.bridge_digest
    log, status = project.capture(*args, env:)
    assert status.success?, log
    assert_includes log, expect, log
    refute_includes log, "ERROR:", log
    assert_equal original, project.bridge_digest, "Godot modified the installed bridge"
    puts log.lines.grep(/PASS:|Play observed|Attach Script has Ruby|unsupported/)
    log
  end
end
