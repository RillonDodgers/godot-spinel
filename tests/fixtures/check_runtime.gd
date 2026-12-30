extends SceneTree

func _initialize():
    verify.call_deferred()

func verify():
    var camera = Camera3D.new()
    var borrowed = Node.new()
    borrowed.name = "Borrowed"
    camera.add_child(borrowed)
    camera.set_script(load("res://runtime_probe.rb"))
    root.add_child(camera)
    var items = camera.get_node_or_null("Items")
    if items:
        items.item_clicked.emit(3, Vector2(5, 9), MOUSE_BUTTON_LEFT)
    var area = camera.get_node_or_null("Area")
    if area:
        area.body_shape_entered.emit(camera.get_camera_rid(), camera, 4, 2)
    for tick in 6:
        await process_frame
    var ok = (not is_instance_valid(borrowed) and camera.has_meta("area_signal")
        and camera.has_meta("received") and camera.has_meta("done")
        and not is_instance_id_valid(camera.get_meta("branch")))
    camera.free()
    if ok:
        print("PASS: concrete delegation, super, construction, signals, values and detached GC")
    quit(0 if ok else 1)
