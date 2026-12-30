extends SceneTree

func _initialize():
    verify.call_deferred()

func verify():
    var camera = Camera3D.new()
    camera.set_script(load("res://runtime_probe.rb"))
    root.add_child(camera)
    var items = camera.get_node_or_null("Items")
    if items:
        items.item_clicked.emit(3, Vector2(5, 9), MOUSE_BUTTON_LEFT)
    for tick in 6:
        await process_frame
    var ok = (camera.has_meta("received") and camera.has_meta("done")
        and not is_instance_id_valid(camera.get_meta("branch")))
    camera.free()
    if ok:
        print("PASS: concrete delegation, super, construction, signals, values and detached GC")
    quit(0 if ok else 1)
