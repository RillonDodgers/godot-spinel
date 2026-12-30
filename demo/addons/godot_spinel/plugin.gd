@tool
extends EditorPlugin

const SCAN_MS := 40
const DEBOUNCE_MS := 75
const SUPERSEDED := 75 # build_native.rb exit status

class GameplayDebugger extends EditorDebuggerPlugin:
	func reload_game(digest: String) -> void:
		var sent := false
		for session in get_sessions():
			if session.is_active():
				session.send_message("spinel:reload", [digest])
				sent = true
		if not sent:
			push_warning("Spinel: no active debugger session for gameplay reload")

class GameplayExport extends EditorExportPlugin:
	signal build_finished(output: String)
	var blocked_option := ""
	var original_template := ""

	func _get_name() -> String:
		return "Spinel"

	func _supports_platform(platform: EditorExportPlatform) -> bool:
		return platform.get_os_name() == "macOS"

	func _export_begin(features: PackedStringArray, debug: bool, _path: String, _flags: int) -> void:
		if "macos" not in features:
			return
		var output := []
		var started := Time.get_ticks_msec()
		var script := ProjectSettings.globalize_path("res://../build.rb")
		if get_option("binary_format/architecture") != "arm64":
			output.append("Select arm64 in Binary Format → Architecture.")
		elif OS.execute("ruby", [script, "release"], output, true) == 0:
			print("Spinel: optimized gameplay ready in %d ms" % (Time.get_ticks_msec() - started))
			build_finished.emit("")
			return
		var message := "Spinel export build failed.\n" + "\n".join(output)
		get_export_platform().add_message(EditorExportPlatform.EXPORT_MESSAGE_ERROR, "Spinel", message)
		build_finished.emit(message)
		# Godot 4.8 ignores callback return values and even error messages.
		# The macOS exporter opens the template BEFORE erasing a previous app.
		blocked_option = "custom_template/debug" if debug else "custom_template/release"
		original_template = get_option(blocked_option)
		get_export_preset().set(blocked_option, "res://project.godot/Spinel-build-failed.zip")

	func _export_end() -> void:
		if blocked_option:
			get_export_preset().set(blocked_option, original_template)
			blocked_option = ""

	func _export_file(path: String, _type: String, features: PackedStringArray) -> void:
		if "macos" in features and path.ends_with(".rb"):
			# Preserve resource identity. The compiled script table supplies
			# the base class, methods and export declarations at runtime.
			add_file(path, "# AOT\n".to_utf8_buffer(), false)
			skip()

var exporter := GameplayExport.new()
var debugger_plugin := GameplayDebugger.new()
var errors: VBoxContainer
var worker := Thread.new()
var sources := {}
var next_scan := 0
var due := 0
var started := 0
var builder := ProjectSettings.globalize_path("res://").path_join("../build.rb")

func _export_result(output: String) -> void:
	_clear_errors()
	if output:
		_show_errors(output)

func _enter_tree() -> void:
	set_process(OS.get_name() != "Windows")
	exporter.build_finished.connect(_export_result)
	add_export_plugin(exporter)
	add_debugger_plugin(debugger_plugin)
	EditorInterface.get_resource_filesystem().filesystem_changed.connect(_refresh_scripts)
	EditorInterface.get_script_editor().editor_script_changed.connect(_ruby_indentation)
	EditorInterface.get_editor_settings().settings_changed.connect(_ruby_indentation, CONNECT_DEFERRED)
	_ruby_indentation.call_deferred()

func _ruby_indentation(_script: Script = null) -> void:
	var editor := EditorInterface.get_script_editor()
	var scripts := editor.get_open_scripts()
	var tabs := editor.get_open_script_editors()
	# Godot 4.8 lists both in tab order, but only the editors include plain text files.
	if scripts.size() != tabs.size():
		_set_ruby_indentation(editor.get_current_script(), editor.get_current_editor())
		return
	for i in scripts.size():
		_set_ruby_indentation(scripts[i], tabs[i])

func _set_ruby_indentation(script: Script, tab: ScriptEditorBase) -> void:
	if script and script.resource_path.ends_with(".rb") and tab:
		var code := tab.get_base_editor() as CodeEdit
		if code:
			code.indent_use_spaces = true
			code.indent_size = 2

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
	EditorInterface.get_script_editor().editor_script_changed.disconnect(_ruby_indentation)
	EditorInterface.get_editor_settings().settings_changed.disconnect(_ruby_indentation)
	remove_export_plugin(exporter)
	exporter.build_finished.disconnect(_export_result)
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
	location.compile(r"(?:^|[/\s])(?:\.\./\.\./|demo/)([^:\n]+\.rb):(\d+):")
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

# Match generate.rb, including helpers. Timestamp resolution can miss fast saves.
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
	var status := OS.execute("ruby", [script, "watch"], output, true)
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
	var status := OS.execute("ruby", [builder, "editor"], output, true)
	if status != 0:
		_show_errors("\n".join(output))
		return false
	return true
