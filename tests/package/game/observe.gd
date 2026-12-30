extends Node
func _process(_delta: float) -> void:
    var value := int(get_parent().position.x)
    FileAccess.open("res://.godot/result-" + str(value), FileAccess.WRITE).store_line(str(OS.get_process_id()))
    set_process(false)
