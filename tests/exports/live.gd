@tool
extends "res://addons/godot_spinel/development.gd"

func _ready() -> void:
    run.call_deferred()

func check(ok: bool, message: String) -> bool:
    if not ok:
        push_error("FAIL: " + message)
        get_tree().quit(1)
    return ok

func frames(count := 6) -> void:
    for i in count:
        await get_tree().process_frame

func field(player: Node, name: StringName) -> EditorProperty:
    for item in EditorInterface.get_inspector().find_children("*", "EditorProperty", true, false):
        if item.get_edited_object() == player and item.get_edited_property() == name:
            return item
    return null

func write(path: String, text: String) -> void:
    var file := FileAccess.open(path, FileAccess.WRITE)
    file.store_string(text)
    file.close()

func run() -> void:
    var fs := EditorInterface.get_resource_filesystem()
    while fs.is_scanning():
        await frames()
    await frames()
    EditorInterface.open_scene_from_path("res://platformer.tscn")
    await frames()
    var player = EditorInterface.get_edited_scene_root().get_node("Player")
    EditorInterface.inspect_object(player)
    await frames()
    var ruby: Script = player.get_script()
    var original := ruby.source_code
    field(player, "speed").emit_changed("speed", 195.0)
    await frames()
    var extra := original.replace("  def initialize", "  export :tuning, default: 2.0\n  def initialize")
    ruby.source_code = extra
    await frames()
    if not check(field(player, "tuning") != null and player.get("tuning") == 2.0, "add field"): return
    ruby.source_code = extra.replace("2.0\n  def initialize", ")\n  def initialize")
    await frames()
    if not check(field(player, "tuning") != null, "incomplete declaration"): return
    ruby.source_code = extra.replace(":tuning", ":position")
    await frames()
    if not check(field(player, "tuning") != null, "reserved property"): return
    ruby.source_code = extra.replace("2.0\n  def initialize", "4.0\n  def initialize")
    await frames()
    if not check(player.get("tuning") == 4.0, "updated default"): return
    ruby.source_code = original
    await frames()
    if not check(field(player, "tuning") == null and player.get("speed") == 195.0, "remove and preserve override"): return
    OS.delay_msec(1100)
    write(ruby.resource_path, extra)
    fs.scan()
    await frames(120)
    if not check(field(player, "tuning") != null and ruby.source_code == extra, "external edit"): return
    var lib := "res://addons/godot_spinel/libgame.dylib" if OS.get_name() == "macOS" else "res://.godot/spinel/libgame.so"
    var previous := FileAccess.get_sha256(lib)
    write(ruby.resource_path, original.replace("motion = velocity", "motion = )"))
    if not check(not _build() and previous != "" and FileAccess.get_sha256(lib) == previous, "failed build"): return
    var line := original.split("motion = velocity")[0].count("\n") + 1
    var link = errors.get_child(0)
    if not check(link is Button and link.text == "%s:%d" % [ruby.resource_path, line], "error location " + link.text): return
    link.pressed.emit()
    await frames()
    var editor := EditorInterface.get_script_editor()
    if not check(editor.get_current_script() == ruby and editor.get_current_editor().get_base_editor().get_caret_line() == line - 1, "error navigation"): return
    var buffer = editor.get_current_editor().get_base_editor()
    if not check("motion = )" in buffer.text, "current failed source"): return
    if not check(buffer.indent_use_spaces and buffer.indent_size == 2, "Ruby indentation"): return
    buffer.text = original
    EditorInterface.edit_script(load("res://check_platformer.gd"))
    await frames()
    var gd = editor.get_current_editor().get_base_editor()
    var settings := EditorInterface.get_editor_settings()
    if not check(gd != buffer and gd.indent_size == settings.get_setting("text_editor/behavior/indent/size")
            and gd.indent_use_spaces == (settings.get_setting("text_editor/behavior/indent/type") == 1),
            "GDScript indentation"): return
    editor.save_all_scripts()
    await frames()
    if not check(FileAccess.get_file_as_string(ruby.resource_path) == original, "Ruby indentation on save"): return
    await frames()
    EditorInterface.inspect_object(player)
    await frames()
    if not check(field(player, "tuning") == null and player.get("speed") == 195.0, "editor save"): return
    if not check(_build() and errors == null, "recovery"): return
    print("PASS: live exports, external edits, failed build, navigation and recovery")
    get_tree().quit()
