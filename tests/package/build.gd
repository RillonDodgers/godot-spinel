@tool
extends "res://addons/godot_spinel/plugin.gd"

func _ready() -> void:
	run.call_deferred()

func run() -> void:
	while EditorInterface.get_resource_filesystem().is_scanning():
		await get_tree().process_frame
	var expected := OS.get_environment("EXPECT_ERROR")
	if OS.has_environment("TEST_MISE"):
		mise = OS.get_environment("TEST_MISE")
	if _build():
		if expected.is_empty():
			print("PASS: project build")
			get_tree().quit()
			return
	else:
		var details: String = errors.get_child(-1).text
		print(details)
		if not expected.is_empty() and expected in details:
			print("PASS: blocked Play")
			get_tree().quit()
			return
	get_tree().quit(1)
