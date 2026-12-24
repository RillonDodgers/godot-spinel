extends SceneTree

# Drive actual input actions, then inspect the native body independently of Ruby.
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
    await ticks(20)
    if not check(body.is_on_floor() and abs(body.position.y - 514) < 1, "gravity", body): return
    Input.action_press("ui_right")
    await ticks(20)
    Input.action_release("ui_right")
    await ticks(2)
    if not check(body.position.x > 530 and body.velocity.x == 0, "walk and stop", body): return
    Input.action_press("ui_accept")
    await ticks(2)
    Input.action_release("ui_accept")
    if not check(body.velocity.y < -900 and not body.is_on_floor(), "jump", body): return
    await ticks(9)
    Input.action_press("ui_accept")
    await ticks(2)
    Input.action_release("ui_accept")
    if not check(body.velocity.y > -900, "no midair jump", body): return
    await ticks(21)
    Input.action_press("ui_right")
    await ticks(28)
    Input.action_release("ui_right")
    if not check(body.is_on_floor() and abs(body.position.y - 119) < 1, "ledge landing", body): return
    Input.action_press("ui_left")
    await ticks(180)
    Input.action_release("ui_left")
    if not check(body.is_on_floor() and abs(body.position.x - 37) < 1, "walk off and hit wall", body): return
    print("PASS: gravity, horizontal input, jump, ledge landing, fall and wall collision")
    quit(0)
