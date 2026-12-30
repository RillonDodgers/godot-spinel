@tool
extends "res://addons/godot_spinel/plugin.gd"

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

func _enter_tree() -> void:
	if OS.get_name() == "macOS":
		var mac := GameplayExport.new()
		mac.build_finished.connect(_export_result)
		exporter = mac
	super()

func _export_result(output: String) -> void:
	_clear_errors()
	if output:
		_show_errors(output)

func _compile(mode: String) -> Dictionary:
	if OS.get_name() != "macOS":
		return super(mode)
	var output := []
	var script := project.path_join("../build.rb")
	var status := OS.execute("ruby", [script, mode], output, true)
	return {"status": status, "output": "\n".join(output)}
