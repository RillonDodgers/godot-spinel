extends SceneTree

func _initialize() -> void:
    run.call_deferred()

func ticks() -> void:
    for i in 6:
        await physics_frame

func check(ok: bool, message: String) -> bool:
    if not ok:
        push_error(message)
        quit(1)
    return ok

func run() -> void:
    var world = load("res://platformer.tscn").instantiate()
    root.add_child(world)
    var player = world.get_node("Player")
    var hud = world.get_node("HUD/Inventory")
    var metals = ["Iron", "Copper", "Gold"]
    await ticks()
    for metal in metals:
        if not check(hud.get_node(metal).text == "0", "initial " + metal): return
    for step in 4:
        var pickup = world.get_node("Section0/Ingot%d" % step)
        var metal = metals[step % 3]
        if not check(pickup.get_node("Icon").frame == hud.get_node(metal + "Slot/Icon").frame, "icon"): return
        player.position = pickup.global_position
        player.velocity = Vector2.ZERO
        await ticks()
        if not check(not is_instance_valid(pickup), "pickup removal"): return
        if not check(hud.get_node(metal).text == ("2" if step == 3 else "1"), "stack " + metal): return
    if not check(world.get_node("HUD/Score").text == "0", "separate coin score"): return
    player.position = world.get_node("Section0/Hazard").global_position
    await ticks()
    if not check(player.position.x == 144 and hud.get_node("Iron").text == "2", "respawn"): return
    player.position = Vector2(6500, 510)
    await ticks()
    if not check(not world.has_node("Section0"), "section unload"): return
    player.position = Vector2(144, 510)
    await ticks()
    if not check(world.has_node("Section0/Coin0") and not world.has_node("Section0/Ingot0"), "backtracking"): return
    print("PASS: ingot icons, stacked counts, respawn and backtracking")
    quit(0)
