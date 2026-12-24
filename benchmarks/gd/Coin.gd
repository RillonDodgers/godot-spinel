extends Area2D
@export var coin_value := 1

func _ready() -> void:
    body_entered.connect(func(body: Node2D) -> void:
        if body is PlatformPlayer:
            (get_node("../..") as Platformer).collect(int(global_position.x), coin_value)
            queue_free())
