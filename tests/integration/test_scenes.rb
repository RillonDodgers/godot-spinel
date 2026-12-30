require_relative "../../lib/tests/integration_test"

class ScenesTest < IntegrationTest
  # Compile and import the fixture project once. Each check gets a fresh Godot process.
  def self.project
    @project ||= if ENV["SPINEL_FOCUSED"]
      require_relative "../../lib/tests/focused_project"
      project = FocusedProject.prepare
      GodotRunner.new(project).import unless (project / ".godot/extension_list.cfg").file?
      project
    else
      root = Pathname(Dir.mktmpdir)
      Minitest.after_run { FileUtils.remove_entry(root) }
      project = Project.copy_project(root, fixtures: true)
      Command.run(*Project::DRIVER, chdir: root)
      GodotRunner.new(project).import
      project
    end
  end

  def test_inventory
    assert_scene_passes("check_inventory.gd")
  end

  def test_exports
    assert_scene_passes("check_exports.rb")
  end

  def test_runtime
    assert_scene_passes("check_runtime.gd")
  end

  def test_bindings
    assert_scene_passes("check_bindings.rb")
  end

  def test_animation
    assert_scene_passes("check_animation.gd")
  end

  def test_resources
    assert_scene_passes("check_resources.gd")
  end

  def test_independent_scene_instances
    assert_scene_passes("check.rb")
  end

  def test_stream
    assert_scene_passes("check_stream.rb")
  end

  def test_platformer_at_30_fps
    assert_scene_passes("check_platformer.gd", fps: 30)
  end

  def test_platformer_at_60_fps
    assert_scene_passes("check_platformer.gd", fps: 60)
  end

  def test_platformer_at_120_fps
    assert_scene_passes("check_platformer.gd", fps: 120)
  end

  def test_motion_at_30_fps
    assert_scene_passes("check_motion.rb", fps: 30)
  end

  def test_motion_at_60_fps
    assert_scene_passes("check_motion.rb", fps: 60)
  end

  def test_motion_at_120_fps
    assert_scene_passes("check_motion.rb", fps: 120)
  end

  def test_mouse_mode
    skip "Mouse mode requires --display and a native display" unless ENV["SPINEL_TEST_DISPLAY"] == "1"
    assert_scene_passes("check_mouse.rb", display: true)
  end

  private

  def assert_scene_passes(script, **options)
    assert_godot(self.class.project, "--script", script, **options)
  end
end
