extends Node2D
var calls := 0

func _ready() -> void:
    hidden.connect(func() -> void:
        calls += 1
        if calls == 20000:
            position = Vector2(calls, 0))
