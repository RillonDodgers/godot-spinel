@tool
extends EditorPlugin

func _ready() -> void:
	run.call_deferred()

func run() -> void:
	while EditorInterface.get_resource_filesystem().is_scanning():
		await get_tree().process_frame
	await get_tree().create_timer(0.4).timeout
	var dialog := ScriptCreateDialog.new()
	EditorInterface.get_base_control().add_child(dialog)
	dialog.config("Node2D", "res://new_player")
	var ruby := false
	for button in dialog.find_children("*", "OptionButton", true, false):
		for i in button.item_count:
			if button.get_item_text(i) == "Ruby":
				ruby = true
	dialog.queue_free()
	print("Attach Script has Ruby: ", ruby)
	if "--first" in OS.get_cmdline_user_args():
		get_tree().quit()
		return
	if not ruby:
		get_tree().quit(1)
		return
	if "--play" in OS.get_cmdline_user_args():
		for value in [42, 49]:
			if value == 49:
				if not EditorInterface.is_playing_scene():
					get_tree().quit(1)
					return
				var file := FileAccess.open("res://lib/nested/helper.rb", FileAccess.WRITE)
				file.store_string("module Helper\n  def self.value\n    12\n  end\nend\n")
				file.close()
				if OS.get_name() == "Windows":
					await get_tree().create_timer(0.5).timeout
			EditorInterface.play_main_scene()
			var deadline := Time.get_ticks_msec() + 30000
			while not FileAccess.file_exists("res://.godot/result-" + str(value)):
				if Time.get_ticks_msec() > deadline:
					push_error("Play failed for value " + str(value))
					get_tree().quit(1)
					return
				await get_tree().process_frame
			print("Play observed ", value)
		EditorInterface.stop_playing_scene()
		await get_tree().create_timer(0.4).timeout
	print("PASS: editor check")
	get_tree().quit()
