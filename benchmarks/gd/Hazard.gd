extends Area2D
@export var restart_from_start := false

func _ready() -> void:
    body_entered.connect(func(body: Node2D) -> void:
        if body is PlatformPlayer:
            body.respawn(restart_from_start))
