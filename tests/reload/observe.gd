extends Node

var previous := 0
var tick := 0
var last := 0
var report := FileAccess.open("res://.godot/report", FileAccess.WRITE)

func _physics_process(_delta: float) -> void:
	var scene := get_tree().current_scene
	if not scene:
		return
	var player = scene.get_node("Player")
	var id := scene.get_instance_id()
	if previous != id:
		previous = id
		tick = 0
		var probe := Node2D.new()
		probe.set_script(load("res://signal_probe.rb"))
		scene.add_child(probe)
		probe.hide()
		assert(probe.position == Vector2(3, 7))
		assert(scene.get_node("Section0/Coin0").get_signal_connection_list("body_entered").size() == 1)
		Input.action_press("ui_right")
	tick += 1
	if tick == 15:
		Input.action_press("ui_accept")
	if tick == 17:
		Input.action_release("ui_accept")
	var now := Time.get_ticks_msec()
	report.store_line(str([OS.get_process_id(), id, tick, player.speed, player.velocity.x, player.velocity.y, player.position.x, now - last]))
	report.flush()
	last = now
