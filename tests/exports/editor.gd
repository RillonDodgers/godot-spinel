@tool
extends EditorPlugin

# Installed only in the temporary project created by check_exports.rb.
func _ready() -> void:
    run.call_deferred()

func check(ok: bool, message: String) -> bool:
    if not ok:
        push_error("FAIL: " + message)
        get_tree().quit(1)
    return ok

func frames() -> void:
    for i in 6:
        await get_tree().process_frame

func edit(node: Node, name: StringName, initial: Variant, value: Variant) -> bool:
    EditorInterface.inspect_object(node)
    await frames()
    var inspector = EditorInterface.get_inspector()
    var field: EditorProperty
    for property in inspector.find_children("*", "EditorProperty", true, false):
        if property.get_edited_object() == node and property.get_edited_property() == name:
            field = property
            break
    if not check(field != null, "missing Inspector field " + name): return false
    if "--reopen" in OS.get_cmdline_user_args():
        return check(node.get(name) == value, "reopen " + name)
    if not check(node.get(name) == initial and typeof(node.get(name)) == typeof(initial), "default " + name): return false
    field.emit_changed(name, value)
    await frames()
    if not check(node.get(name) == value, "change " + name): return false
    var original = node.get_script().get_property_default_value(name)
    if not check(original == initial, "script default " + name): return false
    field.emit_changed(name, original)
    await frames()
    if not check(node.get(name) == initial, "restore " + name): return false
    field.emit_changed(name, value)
    await frames()
    return true

func run() -> void:
    while EditorInterface.get_resource_filesystem().is_scanning():
        await get_tree().process_frame
    await frames()
    for path in ["platformer", "coin", "hazard"]:
        EditorInterface.open_scene_from_path("res://" + path + ".tscn")
        await frames()
        var scene = EditorInterface.get_edited_scene_root()
        if not check(scene != null and scene.scene_file_path == "res://" + path + ".tscn", "open " + path): return
        match path:
            "platformer":
                var player = scene.get_node("Player")
                if not await edit(player, "speed", 360.0, 180.0): return
                if not await edit(player, "jump_force", 760.0, 600.0): return
                if not await edit(player, "gravity", 1700.0, 1200.0): return
                if not await edit(scene, "platform_spacing", 250, 200): return
                if not await edit(scene, "platform_height", 108, 90): return
                if not await edit(scene, "platforms_per_section", 4, 3): return
                if not await edit(scene, "score_prefix", "", "Points "): return
            "coin":
                if not await edit(scene, "coin_value", 1, 7): return
            "hazard":
                if not await edit(scene, "restart_from_start", false, true): return
        if "--reopen" not in OS.get_cmdline_user_args():
            EditorInterface.save_scene_as(scene.scene_file_path, false)
    print("PASS: Inspector exports ", OS.get_cmdline_user_args())
    get_tree().quit()
