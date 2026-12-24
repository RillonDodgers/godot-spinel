@tool
extends EditorPlugin

var errors: VBoxContainer

func _enter_tree() -> void:
	EditorInterface.get_resource_filesystem().filesystem_changed.connect(_refresh_scripts)

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_IN and is_inside_tree():
		_refresh_scripts.call_deferred()

func _refresh_scripts() -> void:
	# Godot handles dirty buffers and conflicts for open script tabs.
	var scene := EditorInterface.get_edited_scene_root()
	if not scene:
		return
	var seen := EditorInterface.get_script_editor().get_open_scripts()
	var nodes := scene.find_children("*", "", true, false)
	nodes.append(scene)
	for node in nodes:
		var ruby: Script = node.get_script()
		if ruby and ruby.resource_path.ends_with(".rb") and ruby not in seen:
			seen.append(ruby)
			var file := FileAccess.open(ruby.resource_path, FileAccess.READ)
			if file:
				ruby.source_code = file.get_as_text()

func _exit_tree() -> void:
	EditorInterface.get_resource_filesystem().filesystem_changed.disconnect(_refresh_scripts)
	_clear_errors()

func _clear_errors() -> void:
	if is_instance_valid(errors):
		remove_control_from_bottom_panel(errors)
		errors.queue_free()
		errors = null

func _open_error(path: String, line: int) -> void:
	_refresh_scripts()
	var script = load(path)
	if script is Script:
		EditorInterface.edit_script(script)
		EditorInterface.get_script_editor().goto_line(line - 1)

func _show_errors(output: String) -> void:
	errors = VBoxContainer.new()
	var location := RegEx.new()
	location.compile(r"(?:^|[/\s])demo/([^:\n]+\.rb):(\d+):")
	for match in location.search_all(output):
		var path := "res://" + match.get_string(1)
		var line := int(match.get_string(2))
		if line > 0 and FileAccess.file_exists(path):
			var link := Button.new()
			link.text = "%s:%d" % [path, line]
			link.pressed.connect(_open_error.bind(path, line))
			errors.add_child(link)
			break
	var details := TextEdit.new()
	details.editable = false
	details.text = output
	details.custom_minimum_size.y = 130
	details.size_flags_vertical = Control.SIZE_EXPAND_FILL
	errors.add_child(details)
	add_control_to_bottom_panel(errors, "Spinel Build")
	make_bottom_panel_item_visible(errors)

func _build() -> bool:
	_clear_errors()
	var output := []
	var builder := ProjectSettings.globalize_path("res://").path_join("../build.sh")
	var status := OS.execute("bash", [builder, "--editor"], output, true)
	if status != 0:
		_show_errors("\n".join(output))
		return false
	return true
