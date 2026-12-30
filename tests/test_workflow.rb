require "minitest/autorun"
require_relative "../src/generate"
require_relative "../tools/project"

class WorkflowTest < Minitest::Test
  include Project

  def setup
    @root = Pathname(Dir.mktmpdir)
    FileUtils.cp("build.rb", @root)
    FileUtils.cp_r("src", @root)
  end

  def teardown
    FileUtils.remove_entry(@root)
  end

  def test_clean_only_removes_generated_outputs
    generated = ["build/wrappers.json", "build/compiled.rb", "build/scripts.sha256",
                 "build/bindings.rb", "build/game-editor.o", "build/spinel/game.c",
                 "demo/addons/godot_spinel/libgame.so", "demo/addons/godot_spinel/.export/libspinel.dylib"]
    keep = ["build/cpp/.revision", "build/runtime/lib/libspinel_rt_pic.a", "build/bench/results.json",
            "build/net/macos.zip", "build/Platformer.app/Contents/info", "demo/addons/godot_spinel/plugin.gd"]

    (generated + keep).each do |name|
      file = @root / name
      file.dirname.mkpath
      file.write("original")
    end
    2.times { system(*DRIVER, "clean", chdir: @root, exception: true) }
    generated.each { |name| refute (@root / name).exist?, name }
    keep.each { |name| assert_equal "original", (@root / name).read, name }
  end

  def test_invalid_mode_fails_before_setup
    _, error, status = Open3.capture3(*DRIVER, "unknown", chdir: @root)
    assert_equal 2, status.exitstatus
    assert_includes error, "invalid choice"
    refute (@root / "build").exist?
  end

  def test_inventory_is_relative_and_skips_hidden_trees_and_addons
    %w[actors/player.rb lib/nested/helper.rb .godot/spinel/entry.rb lib/.hidden/input.rb addons/lib.rb].each do |name|
      path = @root / name
      path.dirname.mkpath
      path.write("")
    end
    assert_equal %w[actors/player.rb lib/nested/helper.rb], Spinel.ruby_files(@root).reject { it.start_with?("src/") || it == "build.rb" }
  end

  def test_fixtures_do_not_overlap_demo
    fixtures = FIXTURES.children.map(&:basename)
    assert_empty fixtures & Spinel.ruby_files("demo").map { Pathname(it).basename }
    assert_empty fixtures & Pathname("demo").children.map(&:basename)
  end
end
