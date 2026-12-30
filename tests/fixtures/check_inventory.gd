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
    var tints = []
    for metal in metals:
        var icon = hud.get_node(metal + "Slot/Icon")
        if not check(icon.get_node("Top") is Polygon2D, "polygon icon " + metal): return
        if not check(icon.modulate not in tints, "distinct tint " + metal): return
        tints.append(icon.modulate)
        if not check(hud.get_node(metal).text == "0", "initial " + metal): return
    for step in 4:
        var pickup = world.get_node("Section0/Ingot%d" % step)
        var metal = metals[step % 3]
        var pickup_icon = pickup.get_node("Icon")
        var hud_icon = hud.get_node(metal + "Slot/Icon")
        if not check(pickup_icon.scene_file_path == hud_icon.scene_file_path, "shared icon"): return
        if not check(pickup_icon.modulate.is_equal_approx(hud_icon.modulate), "tint " + metal): return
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
