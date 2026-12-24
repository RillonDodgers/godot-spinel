extends SceneTree

func _initialize() -> void:
    run.call_deferred()

func check(condition: bool, message: String, body: CharacterBody2D) -> bool:
    if not condition:
        printerr("FAIL: ", message, " at ", body.position, " velocity ", body.velocity)
        quit(1)
    return condition

func ticks(count: int) -> void:
    for i in count:
        await physics_frame

func run() -> void:
    var scene = load("res://platformer.tscn").instantiate()
    root.add_child(scene)
    var body: CharacterBody2D = scene.get_node("Player")
    var score = scene.get_node("HUD/Score")
    await ticks(20)
    if not check(body.is_on_floor() and abs(body.position.y - 510) < 1, "gravity", body): return
    var coin = scene.get_node("Section0/Coin0")
    if not check(coin.get_signal_connection_list("body_entered").size() == 1, "signal connection", body): return
    Input.action_press("ui_right")
    await ticks(6)
    Input.action_press("ui_accept")
    await ticks(2)
    Input.action_release("ui_accept")
    if not check(body.velocity.y < -650 and not body.is_on_floor(), "jump", body): return
    await ticks(9)
    Input.action_press("ui_accept")
    await ticks(2)
    Input.action_release("ui_accept")
    if not check(body.velocity.y > -550, "no midair jump", body): return
    await ticks(14)
    Input.action_release("ui_right")
    await ticks(24)
    if not check(body.is_on_floor() and abs(body.position.y - 402) < 1 and body.velocity.x == 0, "platform landing", body): return
    if not check(not is_instance_valid(coin) and score.text == "1", "collection and queue_free", body): return
    Input.action_press("ui_right")
    await ticks(76)
    Input.action_release("ui_right")
    if not check(body.position.x < 220 and score.text == "1", "hazard respawn", body): return
    Input.action_press("ui_left")
    await ticks(50)
    Input.action_release("ui_left")
    if not check(body.is_on_floor() and abs(body.position.x - 18) < 1, "left wall", body): return
    body.position = Vector2(1200, 510)
    Input.action_press("ui_right")
    await ticks(40)
    Input.action_release("ui_right")
    if not check(body.position.x > 1400 and body.is_on_floor() and scene.has_node("Section3"), "floor seam and streaming", body): return
    var probe = Node2D.new()
    probe.set_script(load("res://signal_probe.rb"))
    scene.add_child(probe)
    probe.hide()
    if not check(probe.position == Vector2(3, 7), "both captured blocks after GC", body): return
    probe.set_script(null)
    if not check(probe.get_signal_connection_list("hidden").is_empty(), "disconnect on detach", body): return
    print("PASS: jump, one-way landing, collection, score, respawn, wall and signal lifetime")
    quit(0)
