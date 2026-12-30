require_relative "../../lib/tests/integration_test"

class BuildCLITest < IntegrationTest
  def setup
    super
    Project.stage_build(root)
  end

  def test_help_prints_the_modes_without_setup
    output = Command.output(*DRIVER, "--help", chdir: root)
    assert_equal "Usage: ruby build.rb [optimized|editor|watch|release|coverage|package|clean] [--timing]", output
    refute_path_exists root / "build"
  end

  def test_package_rejects_non_demo_profiles_before_preparing_dependencies
    log, status = Command.capture(*DRIVER, "package", env: { "SPINEL_PROFILE" => "expanded" }, chdir: root, timeout: 5)
    refute status.success?
    assert_includes log, "Package the demo binding profile only"
    refute_path_exists root / "build/extension_api.json"
  end

  def test_clean_only_removes_generated_outputs
    generated = ["build/wrappers.json", "build/compiled.rb", "build/scripts.sha256",
                 "build/bindings.rb", "build/game-editor.o", "build/spinel/game.c",
                 "demo/addons/godot_spinel/libgame.so", "demo/addons/godot_spinel/.export/libspinel.dylib"]
    keep = ["build/cpp/.revision", "build/runtime/lib/libspinel_rt_pic.a", "build/bench/results.json",
            "build/net/macos.zip", "build/Platformer.app/Contents/info", "demo/addons/godot_spinel/plugin.gd"]

    (generated + keep).each do |name|
      file = root / name
      file.dirname.mkpath
      file.write("original")
    end
    2.times { system(*DRIVER, "clean", chdir: root, exception: true) }
    generated.each { |name| refute (root / name).exist?, name }
    keep.each { |name| assert_equal "original", (root / name).read, name }
  end

  def test_invalid_mode_fails_before_setup
    _, error, status = Open3.capture3(*DRIVER, "unknown", chdir: root)
    assert_equal 2, status.exitstatus
    assert_includes error, "invalid choice"
    refute (root / "build").exist?
  end
end
