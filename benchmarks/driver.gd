extends Node

const KERNELS := ["numeric", "create", "reuse", "position", "allocate"]
const EXPECTED := [Vector2(-1.819186, -1.300357), Vector2(2, -3), Vector2(2, -3),
                   Vector2(100001, 2), Vector2(132640, 2)]
const OPS := [500000, 200000, 200000, 50000, 100000]
var listener: PackedScene = load("res://Listener.tscn")
var kernel: PackedScene = load("res://KernelBench.tscn")
var actor: PackedScene = load("res://Tick.tscn")

func _ready() -> void:
    print("BEGIN ", Time.get_ticks_usec())
    run.call_deferred()

func check(ok: bool, detail: Variant) -> void:
    if not ok:
        printerr("INVALID ", detail)
        get_tree().quit(1)

func report(label: String, units: int, warm: int, times: Array, state: Variant) -> void:
    print("DATA ", JSON.stringify({"name": label, "units": units, "warm": warm,
        "us": times, "state": state}))

func batch(mode: int) -> void:
    var times := []
    var result: Vector2
    for i in 12:
        var node := kernel.instantiate() as Node2D
        node.position.x = mode
        var start := Time.get_ticks_usec()
        add_child(node)
        times.append(Time.get_ticks_usec() - start)
        result = node.position
        check(result.distance_to(EXPECTED[mode]) < 0.00001, [mode, result])
        node.free()
    report(KERNELS[mode], OPS[mode], 3, times, str(result))

func events() -> void:
    var scenes := []
    var signals := []
    for i in 12:
        var start := Time.get_ticks_usec()
        for j in 1000:
            var child := listener.instantiate()
            add_child(child)
            child.free()
        scenes.append(Time.get_ticks_usec() - start)
        var node := listener.instantiate() as Node2D
        add_child(node)
        check(node.get_signal_connection_list("hidden").size() == 1, "connection")
        start = Time.get_ticks_usec()
        for j in 20000:
            node.hidden.emit()
        signals.append(Time.get_ticks_usec() - start)
        check(node.position.x == 20000, node.position)
        node.free()
    report("attach_connect_free", 1000, 3, scenes, get_child_count())
    report("delivery", 20000, 3, signals, 20000)

func frames(count: int) -> void:
    await get_tree().process_frame
    var group := Node.new()
    add_child(group)
    for i in count:
        group.add_child(actor.instantiate())
    var times := []
    var start := Time.get_ticks_usec()
    for i in 300:
        await get_tree().process_frame
        var now := Time.get_ticks_usec()
        times.append(now - start)
        start = now
    for child: Node2D in group.get_children():
        check(child.position.x == 300, child.position)
    group.free()
    # Exclude final frame which publishes each node's count.
    times.pop_back()
    report("callbacks" if count else "empty", maxi(1, count), 49, times, count)

func platform() -> void:
    var world: Node = load("res://platformer.tscn").instantiate()
    add_child(world)
    var body: CharacterBody2D = world.get_node("Player")
    var score: Label = world.get_node("HUD/Score")
    var times := []
    var jumps := 0
    var resets := 0
    var trace := 0
    var sections := 0
    await get_tree().physics_frame
    var start := Time.get_ticks_usec()
    for i in 18000:
        var tick := i % 180
        var section := i / 180
        if tick == 0:
            body.position = Vector2(section * 1280 + 144, 490)
            body.velocity = Vector2.ZERO
        if tick == 20 or tick == 81: Input.action_press("ui_right")
        if tick == 26: Input.action_press("ui_accept")
        if tick == 28: Input.action_release("ui_accept")
        if tick == 55 or tick == 157: Input.action_release("ui_right")
        var x := body.position.x
        await get_tree().physics_frame
        if body.position.x < x - 300: resets += 1
        if body.velocity.y < -740: jumps += 1
        if tick == 100:
            check(world.has_node("Section%d" % (section + 2)), section)
            sections += 1
        trace = (trace * 31 + roundi(body.position.x) + roundi(body.position.y) * 17 + int(score.text)) % 2147483647
        var now := Time.get_ticks_usec()
        times.append(now - start)
        start = now
    var state := [jumps, resets, int(score.text), sections, trace]
    check(state == [100, 72, 100, 100, 666048277], state)
    report("platform", 1, 1800, times, state)
    world.free()

func run() -> void:
    if "--soak" in OS.get_cmdline_user_args():
        for cycle in 20:
            await platform()
            await get_tree().process_frame
        get_tree().quit()
        return
    for mode in KERNELS.size():
        batch(mode)
    events()
    await frames(0)
    await frames(2000)
    await platform()
    get_tree().quit()
