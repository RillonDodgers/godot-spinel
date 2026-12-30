extends SceneTree

const ADDON = "res://addons/godot_spinel/"
var ruby
var packed: PackedScene

func _initialize() -> void:
    run.call_deferred()

func check(ok: bool, message: String) -> bool:
    if not ok:
        push_error("FAIL: " + message)
        quit(1)
    return ok

func publish(version: String) -> bool:
    var target := ADDON + "libgame.dylib" if OS.get_name() == "macOS" else "res://.godot/spinel/libgame.so"
    var stage := ADDON + ".staging"
    return DirAccess.copy_absolute(ADDON + version, stage) == OK and DirAccess.rename_absolute(stage, target) == OK

func play(changed: bool) -> bool:
    if not await load("res://check_resources.gd").verify(self): return false
    var world := packed.instantiate()
    root.add_child(world)
    var player = world.get_node("Player")
    for i in 20:
        await physics_frame
    if not check(ruby.reload_gameplay() == ERR_BUSY, "reload during live attachments"): return false
    if not check(player.speed == (400.0 if changed else 360.0), "cached script default"): return false
    var coin = world.get_node("Section0/Coin0")
    if not check(coin.get_signal_connection_list("body_entered").size() == 1, "coin connection"): return false
    Input.action_press("ui_right")
    for i in 3:
        await physics_frame
    Input.action_release("ui_right")
    if not check(player.velocity.x == (800.0 if changed else 360.0), "movement " + str(player.velocity)): return false
    player.position = coin.global_position
    for i in 5:
        await physics_frame
    if not check(not is_instance_valid(coin) and world.get_node("HUD/Score").text == "1", "collection"): return false
    var probe = Node2D.new()
    probe.set_script(load("res://signal_probe.rb"))
    world.add_child(probe)
    probe.hide()
    if not check(probe.position == Vector2(3, 7), "blocks after GC"): return false
    world.queue_free()
    await process_frame
    await process_frame
    return check(not is_instance_valid(world), "scene teardown")

func run() -> void:
    for i in Engine.get_script_language_count():
        var language = Engine.get_script_language(i)
        if language.get_class() == "RubyLanguage":
            ruby = language
    if not check(ruby != null, "Ruby language"): return
    packed = load("res://platformer.tscn")
    if not await play(false): return
    if not check(publish(".invalid") and ruby.reload_gameplay() == ERR_INVALID_DATA, "ABI rejection"): return
    if not await play(false): return
    if not check(publish(".mismatch") and ruby.reload_gameplay() == ERR_INVALID_DATA, "binding mismatch"): return
    if not await play(false): return
    for i in 42:
        var changed := i % 2 == 0
        if not check(publish(".changed" if changed else ".original"), "publish"): return
        var status = ruby.reload_gameplay()
        if not check(status == OK, "swap %d returned %s" % [i, status]): return
        if not await play(changed): return
    print("PASS: 42 platformer swaps, busy guard, ABI rejection, defaults, movement, pickups and GC")
    quit(0)
