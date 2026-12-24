extends SceneTree

func _initialize() -> void:
    run.call_deferred()

func run() -> void:
    var packed = load("res://probe.tscn")
    for iteration in 2:
        var scene = packed.instantiate()
        var expanded = FileAccess.file_exists("res://expanded.rb")
        if expanded:
            var extra = Node2D.new()
            extra.name = "Extra"
            extra.set_script(load("res://expanded.rb"))
            scene.add_child(extra)
            var grid = GridContainer.new()
            grid.name = "Grid"
            extra.add_child(grid)
            var line = Line2D.new()
            line.name = "Line"
            extra.add_child(line)
        root.add_child(scene)
        for tick in 5:
            await physics_frame
        var bar: ProgressBar = scene.get_node("Bar")
        var ray: RayCast2D = scene.get_node("Ray")
        var ok = (bar.max_value == 200 and bar.value == 125 and not bar.show_percentage
            and scene.get_node("Fill").color == Color.RED
            and scene.get_node("Triangle").color == Color.GREEN
            and not scene.has_node("Gone") and ray.get_collider() == scene.get_node("Floor"))
        if expanded:
            ok = ok and scene.get_node("Extra/Grid").columns == 3 and scene.get_node("Extra/Line").width == 7
        var connected = bar.changed.get_connections().size()
        scene.set_script(null)
        ok = ok and connected == bar.changed.get_connections().size() + 1
        scene.free()
        await process_frame
        if not ok:
            printerr("FAIL: native family state on scene ", iteration)
            quit(1)
            return
    print("PASS: inherited Range, signal cleanup, colors, freed child, ray obstacle and scene replacement")
    quit()
