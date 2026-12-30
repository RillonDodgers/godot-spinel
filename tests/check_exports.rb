require_relative "support"
include Checks

temporary_project do |root|
  project = root / "demo"
  copy_tree("demo", project, [".godot"])
  (project / ".godot").mkdir
  unless gameplay(project).exist?
    gameplay(project).dirname.mkpath
    FileUtils.cp(gameplay(Pathname("demo")), gameplay(project))
  end
  (project / ".godot/extension_list.cfg").write("res://addons/godot_spinel/spinel.gdextension\n")
  FileUtils.cp("tests/exports/editor.gd", project / "addons/godot_spinel/development.gd")
  run(project, "--editor", "--", "--save")
  run(project, "--editor", "--", "--reopen")
  run(project, "--script", File.expand_path("tests/exports/runtime.gd"))
end
