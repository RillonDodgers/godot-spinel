@tool
extends "res://addons/godot_spinel/development.gd"

func _ready() -> void:
	run.call_deferred()

func run() -> void:
	while EditorInterface.get_resource_filesystem().is_scanning():
		await get_tree().process_frame
	await get_tree().create_timer(3.0).timeout
	EditorInterface.open_scene_from_path("res://platformer.tscn")
	await get_tree().process_frame
	var root := get_tree().root
	for menu in root.find_children("*", "PopupMenu", true, false):
		for index in menu.item_count:
			if menu.get_item_text(index) == "Export..." and menu.name == "Project":
				menu.id_pressed.emit(menu.get_item_id(index))
	await get_tree().process_frame
	for dialog in root.find_children("*", "Window", true, false):
		if dialog.visible and dialog.title.contains("Export"):
			export_platformer(dialog)
			return

func export_platformer(dialog: Window) -> void:
	for presets in dialog.find_children("*", "ItemList", true, false):
		if presets.item_count and presets.get_item_text(0).begins_with("macOS"):
			presets.select(0)
			presets.item_selected.emit(0)
	for button in dialog.find_children("*", "Button", true, false):
		if button.text == "Export Project..." and not button.disabled:
			button.pressed.emit()
			break
	for picker in dialog.find_children("*", "EditorFileDialog", false, false):
		if picker.visible:
			picker.hide()
			picker.file_selected.emit(ProjectSettings.globalize_path("res://../Editor.app"))
			dialog.hide()
			print("PASS: editor export")
			return
