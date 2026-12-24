extends Node

var previous := 0
var report := FileAccess.open("res://.godot/ticks", FileAccess.WRITE)

func _ready() -> void:
	process_physics_priority = 100
	Input.action_press("ui_right")

func _physics_process(_delta: float) -> void:
	var scene := get_tree().current_scene
	if scene and scene.get_instance_id() != previous:
		previous = scene.get_instance_id()
		var player = scene.get_node("Player")
		report.store_line(str([Time.get_unix_time_from_system() * 1000, OS.get_process_id(), previous, player.velocity.x]))
		report.flush()
