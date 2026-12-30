require_relative "../../lib/tests/integration_test"
require_relative "../../lib/tests/build_helpers"

class IterationTest < IntegrationTest
  include BuildHelpers

  def setup
    super
    @project = copy_project(root, fixtures: true)
    @cache = root / "build"
    @addon = @project / "addons/godot_spinel"
    FileUtils.cp("tests/exports/live.gd", @addon / "live.gd")
    config = @addon / "plugin.cfg"
    config.write(config.read.gsub("development.gd", "live.gd"))
    build("Initial")
    @library = gameplay(@project)
    @host = bridge(@project)
    @initial = stamps
    @binding_stamp = (@cache / "binding-names.json").mtime
  end

  def test_edits_only_rebuild_affected_outputs
    check_edit("Gameplay", "platform_player.rb", "* speed", "* speed * 0.5")
    check_edit("Helper", "lib/movement.rb", "120.0", "130.0")
    check_edit("Export", "platform_player.rb", "360.0", "380.0", metadata_changed: true)
  end

  def test_script_discovery_tracks_add_rename_and_remove
    added = @project / "added.rb"
    renamed = @project / "renamed.rb"

    write_script(added)
    assert_script_change("Add", "added.rb", skew: true)

    added.rename(renamed)
    assert_script_change("Rename", "renamed.rb", skew: true)

    renamed.unlink
    assert_script_change("Remove", "check_motion.rb", skew: false)

    assert_godot(@project, "--editor")
    assert_godot(@project, "--script", "check_platformer.gd")
  end

  def test_unchanged_build_preserves_outputs_after_reformat
    names = @cache / "binding-names.json"
    stamp = names.mtime
    FileUtils.touch(root / ".clang-format")
    build("Reformat with identical settings")
    assert_operator names.mtime, :>, stamp
    assert_equal @initial, stamps
    stamp = names.mtime
    build("Unchanged")
    assert_equal stamp, names.mtime
    assert_equal @initial, stamps
  end

  private

  def write_script(script)
    script.write(<<~SOURCE)
      class Added < Godot::SceneTree
        def _initialize
          add_scene("res://player.tscn", "Player")
          node = get_node_2d("Player")
          node.skew = 0.25
          if (node.skew - 0.25).abs < 0.001
            puts "PASS: added script and newly referenced property"
            quit(0)
          else
            quit(1)
          end
        end
      end
    SOURCE
  end

  def assert_script_change(change, probe, skew:)
    before = stamps
    build("#{change} script")
    after = stamps
    [@host.basename.to_s, "ruby.o"].each do |name|
      assert_equal before.fetch(name), after.fetch(name), name
    end
    compiled = (game_cache(root) / "compiled.rb").read
    assert_equal skew, compiled.include?("def get_skew")
    assert_matches_clean_build(probe)
  end

  def stamps
    files = [@host, @library, @cache / "bindings.rb", @cache / "bindings.inc"]
    files.concat(@cache.glob("*.o"), game_cache(root).glob("*.o"))
    files.to_h { [it.basename.to_s, it.mtime] }
  end

  def check_edit(label, filename, old, new, metadata_changed: false)
    path = @project / filename
    original = path.read
    assert_includes original, old, filename
    path.write(original.gsub(old, new))
    before = stamps
    build(label)
    after = stamps
    [@host.basename.to_s, "ruby.o", "runtime.o"].each { |name| assert_equal @initial.fetch(name), after.fetch(name), name }
    assert_equal @binding_stamp, (@cache / "binding-names.json").mtime
    name = @library.basename.to_s
    refute_equal before.fetch(name), after.fetch(name)
    assert_equal metadata_changed, after.fetch("scripts.o") != before.fetch("scripts.o")
    path.write(original)
    build("Restore original")
  end
end
