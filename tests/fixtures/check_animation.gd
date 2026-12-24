extends SceneTree

func _initialize() -> void:
    run.call_deferred()

func run() -> void:
    for round_index in 2:
        var panel = load("res://animation.tscn").instantiate()
        root.add_child(panel)
        var button: Button = panel.get_node("Play")
        var timer: Timer = panel.get_node("Timer")
        var sprite: AnimatedSprite2D = panel.get_node("Sprite")
        var status: Label = panel.get_node("Status")
        if button.button_mask != 3 or button.pressed.get_connections().size() != 1:
            printerr("FAIL: combined mouse mask or signal connection")
            quit(1)
            return
        await process_frame
        for down in [true, false]:
            var event = InputEventMouseButton.new()
            event.position = button.get_global_rect().get_center()
            event.button_index = MOUSE_BUTTON_LEFT
            event.pressed = down
            root.push_input(event, true)
        if not sprite.is_playing() or timer.is_stopped() or status.text != "Playing":
            printerr("FAIL: button did not start animation")
            quit(1)
            return
        await create_timer(0.33).timeout
        if sprite.frame != 1:
            printerr("FAIL: animation frame did not advance")
            quit(1)
            return
        await create_timer(1.9).timeout
        if sprite.is_playing() or not timer.is_stopped() or status.text != "Stopped 1":
            printerr("FAIL: expected one stop, got ", status.text)
            quit(1)
            return
        if round_index == 0:
            panel.remove_child(button)
            if button.pressed.has_connections() or not timer.timeout.has_connections():
                printerr("FAIL: source exit disconnected the wrong signal")
                button.free()
                quit(1)
                return
            button.free()
        else:
            panel.set_script(null)
            if button.pressed.has_connections() or timer.timeout.has_connections():
                printerr("FAIL: child connection survived owner detach")
                quit(1)
                return
        panel.free()
    print("PASS: button mask, play, one timeout, scene replacement and endpoint cleanup")
    quit(0)
