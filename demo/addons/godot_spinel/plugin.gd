@tool
extends EditorPlugin

const SCAN_MS := 40
const DEBOUNCE_MS := 75
const SUPERSEDED := 75 # build_native.py exit status

class GameplayDebugger extends EditorDebuggerPlugin:
	func reload_game(digest: String) -> void:
		var sent := false
		for session in get_sessions():
			if session.is_active():
				session.send_message("spinel:reload", [digest])
				sent = true
		if not sent:
			push_warning("Spinel: no active debugger session for gameplay reload")

var debugger_plugin := GameplayDebugger.new()
var errors: VBoxContainer
var worker := Thread.new()
var sources := {}
var next_scan := 0
var due := 0
var started := 0
var builder := ProjectSettings.globalize_path("res://").path_join("../build.sh")

func _enter_tree() -> void:
	add_debugger_plugin(debugger_plugin)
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
	remove_debugger_plugin(debugger_plugin)
	if worker.is_started():
		worker.wait_to_finish()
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

# Match generate.py, including helpers. Timestamp resolution can miss fast saves.
func _scan(path := "res://", result := {}) -> Dictionary:
	var directory := DirAccess.open(path)
	if directory:
		directory.include_hidden = false
		for name in directory.get_files():
			if name.ends_with(".rb"):
				var file := path.path_join(name)
				result[file] = FileAccess.get_sha256(file)
		for name in directory.get_directories():
			if not (path == "res://" and name == "addons") and not directory.is_link(name):
				_scan(path.path_join(name), result)
	return result

static func _compile(script: String) -> Dictionary:
	var output := []
	var status := OS.execute("bash", [script, "--editor", "--watch"], output, true)
	return {"status": status, "output": "\n".join(output)}

func _process(_delta: float) -> void:
	var playing := EditorInterface.is_playing_scene()
	var finished := worker.is_started() and not worker.is_alive()
	if not playing:
		due = 0
		if finished:
			worker.wait_to_finish()
		return
	var now := Time.get_ticks_msec()
	if finished or now >= next_scan:
		next_scan = now + SCAN_MS
		var current := _scan()
		if current != sources:
			sources = current
			due = now + DEBOUNCE_MS
	if finished:
		var result: Dictionary = worker.wait_to_finish()
		if due or result.status == SUPERSEDED:
			print("Spinel: discarded superseded build")
			if not due:
				due = now + DEBOUNCE_MS
		elif result.status != 0 or not "SPINEL_GAME " in result.output:
			print("Spinel: build failed, keeping current scene")
			_show_errors(result.output)
		else:
			var digest: String = result.output.rsplit("SPINEL_GAME ", true, 1)[1].strip_edges()
			print("Spinel: built in %d ms, requesting scene restart" % (now - started))
			debugger_plugin.reload_game(digest)
	if due and now >= due and not worker.is_started():
		due = 0
		_clear_errors()
		started = now
		print("Spinel: compiling saved Ruby changes")
		var error := worker.start(_compile.bind(builder))
		if error != OK:
			_show_errors(error_string(error))

func _build() -> bool:
	# A new Play session must never inherit the preceding session's result.
	if worker.is_started():
		worker.wait_to_finish()
	due = 0
	sources = _scan()
	_clear_errors()
	var output := []
	var status := OS.execute("bash", [builder, "--editor"], output, true)
	if status != 0:
		_show_errors("\n".join(output))
		return false
	return true
