extends SceneTree

func _initialize() -> void:
    run.call_deferred()

func run() -> void:
    var ok = await verify(self)
    if ok:
        print("PASS: borrowed nodes, retained texture and collision, GC and release")
    quit(0 if ok else 1)

static func verify(tree: SceneTree) -> bool:
    var scene = load("res://check_resources.tscn").instantiate()
    var sprite: Sprite2D = scene.get_node("Body/Sprite")
    sprite.texture = GradientTexture2D.new()
    var texture = weakref(sprite.texture)
    tree.root.add_child(scene)
    for tick in 5:
        await tree.physics_frame
    var status = scene.get_node("Body/Status").text
    var assigned = sprite.texture != null and sprite.texture == texture.get_ref()
    scene.free()
    await tree.process_frame
    if status != "Passed" or not assigned or texture.get_ref() != null:
        printerr("FAIL: resource probe ", status, ", assigned ", assigned, ", leaked ", texture.get_ref())
        return false
    return true
