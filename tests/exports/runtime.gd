extends SceneTree

func _initialize() -> void:
    run.call_deferred()

func check(ok: bool, message: String) -> bool:
    if not ok:
        push_error("FAIL: " + message)
        quit(1)
    return ok

func ticks(count: int) -> void:
    for i in count:
        await physics_frame

func run() -> void:
    var packed = load("res://platformer.tscn")
    var world = packed.instantiate()
    var player = world.get_node("Player")
    var other = packed.instantiate()
    var second = other.get_node("Player")
    second.speed = 99.0
    if not check(second.speed == 99.0 and player.speed == 180.0, "independent players"): return
    if not check(second.property_can_revert("speed") and second.property_get_revert("speed") == 360.0, "default speed"): return
    other.free()
    root.add_child(world)
    await ticks(20)
    var section = world.get_node("Section0")
    if not check(not section.has_node("Platform3"), "density"): return
    if not check(section.get_node("Platform1").position.x == 540 and section.get_node("Platform0").position.y == 450, "spacing and height"): return
    var start = player.position.x
    Input.action_press("ui_right")
    await ticks(10)
    Input.action_release("ui_right")
    if not check(abs(player.position.x - start - 30.0) < 0.1, "180 px/s"): return
    Input.action_press("ui_accept")
    await ticks(2)
    Input.action_release("ui_accept")
    if not check(abs(player.velocity.y + 600.0) < 0.1, "jump force"): return
    await ticks(1)
    if not check(abs(player.velocity.y + 580.0) < 0.1, "gravity"): return
    player.velocity = Vector2.ZERO
    player.position = section.get_node("Coin0").global_position
    await ticks(6)
    if not check(world.get_node("HUD/Score").text == "Points 7", "coin value and prefix"): return
    player.position = world.get_node("Section1/Hazard").global_position
    await ticks(6)
    if not check(abs(player.position.x - 144) < 0.1, "restart at beginning"): return
    print("PASS: independent instances and compiled gameplay with nine saved overrides")
    quit(0)
