extends Node2D
var ticks := 0

func _process(_delta: float) -> void:
    ticks += 1
    if ticks == 300:
        position = Vector2(ticks, 0)
