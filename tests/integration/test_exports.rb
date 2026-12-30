require_relative "../../lib/tests/integration_test"
require_relative "../../lib/tests/build_helpers"

class ExportsTest < IntegrationTest
  include BuildHelpers

  def test_inspector_changes_survive_reopening_and_runtime
    project = root / "demo"
    copy_tree("demo", project, [".godot"])
    (project / ".godot").mkdir
    unless gameplay(project).exist?
      gameplay(project).dirname.mkpath
      FileUtils.cp(gameplay(Pathname("demo")), gameplay(project))
    end
    (project / ".godot/extension_list.cfg").write("res://addons/godot_spinel/spinel.gdextension\n")
    FileUtils.cp("tests/exports/editor.gd", project / "addons/godot_spinel/development.gd")
    assert_godot(project, "--editor", "--", "--save")
    assert_godot(project, "--editor", "--", "--reopen")
    assert_godot(project, "--script", File.expand_path("tests/exports/runtime.gd"))
  end
end
