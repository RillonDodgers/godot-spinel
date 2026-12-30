require_relative "support"

class IterationCheck
  include Checks

  def initialize(root)
    @root = root
    @project = copy_project(root, fixtures: true)
    @cache = root / "build"
    @addon = @project / "addons/godot_spinel"
  end

  def main
    FileUtils.cp("tests/exports/live.gd", @addon / "live.gd")
    config = @addon / "plugin.cfg"
    config.write(config.read.gsub("development.gd", "live.gd"))
    check_unchanged_build
    check_edit("Gameplay", "platform_player.rb", "* speed", "* speed * 0.5")
    check_edit("Helper", "lib/movement.rb", "120.0", "130.0")
    check_edit("Export", "platform_player.rb", "360.0", "380.0", metadata_changed: true)
    check_script_paths
    run(@project, "--editor")
    run(@project, "--script", "check_platformer.gd")
  end

  def check_script_paths
    script = @project / "added.rb"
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
    %w[Add Rename Remove].each do |change|
      if change == "Rename"
        script.rename(@project / "renamed.rb")
        script = @project / "renamed.rb"
      elsif change == "Remove"
        script.unlink
      end
      before = stamps
      build(@root, change + " script")
      after = stamps
      [@host.basename.to_s, "ruby.o"].each { |name| assert(before.fetch(name) == after.fetch(name), name) }
      assert((game_cache(@root) / "compiled.rb").read.include?("def get_skew") == script.exist?)
      compare_clean(@root, script.exist? ? script.basename.to_s : "check_motion.rb")
    end
  end

  def check_unchanged_build
    build(@root, "Initial")
    @library = gameplay(@project)
    @host = bridge(@project)
    @initial = stamps
    names = @cache / "binding-names.json"
    stamp = names.mtime
    FileUtils.touch(@root / ".clang-format")
    build(@root, "Reformat with identical settings")
    assert(names.mtime > stamp)
    assert(stamps == @initial)
    @binding_stamp = names.mtime
    build(@root, "Unchanged")
    assert(stamps == @initial)
  end

  def stamps
    [@host, @library, @cache / "bindings.rb", @cache / "bindings.inc", *@cache.glob("*.o"), *game_cache(@root).glob("*.o")].to_h { [it.basename.to_s, it.mtime] }
  end

  def check_edit(label, filename, old, new, metadata_changed: false)
    path = @project / filename
    original = path.read
    assert(original.include?(old))
    path.write(original.gsub(old, new))
    before = stamps
    build(@root, label)
    after = stamps
    [@host.basename.to_s, "ruby.o", "runtime.o"].each { |name| assert(@initial.fetch(name) == after.fetch(name), name) }
    assert((@cache / "binding-names.json").mtime == @binding_stamp)
    name = @library.basename.to_s
    assert(after.fetch(name) != before.fetch(name))
    assert((after.fetch("scripts.o") != before.fetch("scripts.o")) == metadata_changed)
    path.write(original)
    build(@root, "Restore original")
  end
end

Project.temporary_project { IterationCheck.new(it).main }
