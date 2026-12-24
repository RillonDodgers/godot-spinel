class_name PlatformPlayer
extends CharacterBody2D

@export var speed := 360.0
@export var jump_force := 760.0
@export var gravity := 1700.0
var pending := false
var restart := false

func respawn(from_start: bool) -> void:
    pending = true
    restart = from_start

func _physics_process(delta: float) -> void:
    if pending:
        var section := 0 if restart else int(position.x / 1280)
        position = Vector2(section * 1280 + 144, 490)
        velocity = Vector2.ZERO
        pending = false
        return
    var motion := velocity
    motion.x = Input.get_axis("ui_left", "ui_right") * speed
    if is_on_floor():
        if Input.is_action_just_pressed("ui_accept"):
            motion.y = -jump_force
    else:
        motion.y += gravity * delta
    velocity = motion
    move_and_slide()
