@tool
extends "res://addons/godot_spinel/development.gd"

func _ready() -> void:
	run.call_deferred()

func run() -> void:
	while EditorInterface.get_resource_filesystem().is_scanning():
		await get_tree().process_frame
	await get_tree().create_timer(0.3).timeout
	EditorInterface.play_main_scene()
	while not FileAccess.file_exists("res://.godot/stop"):
		await get_tree().process_frame
		if FileAccess.file_exists("res://.godot/save"):
			EditorInterface.edit_script(load("res://platform_player.rb"))
			await get_tree().process_frame
			var editor := EditorInterface.get_script_editor()
			editor.get_current_editor().get_base_editor().text = FileAccess.get_file_as_string("res://.godot/save")
			editor.save_all_scripts()
			DirAccess.remove_absolute("res://.godot/save")
		if is_instance_valid(errors) and errors.get_child(0) is Button and not FileAccess.file_exists("res://.godot/error"):
			FileAccess.open("res://.godot/error", FileAccess.WRITE).store_string(errors.get_child(0).text)
	EditorInterface.stop_playing_scene()
	get_tree().quit()
