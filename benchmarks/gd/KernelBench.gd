extends Node2D

class Particle:
    var x: int
    func _init(value: int) -> void:
        x = value

func _ready() -> void:
    var x := 1.0
    var y := 2.0
    var v := Vector2(x, y)
    match int(position.x):
        0:
            for i in 500000:
                y -= x * 0.001
                x += y * 0.001
        1:
            for i in 200000:
                v = Vector2(v.x + v.y, -v.x)
            x = v.x
            y = v.y
        2:
            for i in 200000:
                var old := v.x
                v.x += v.y
                v.y = -old
            x = v.x
            y = v.y
        3:
            position = v
            for i in 50000:
                var p := position
                p.x += p.y
                position = p
            x = position.x
        4:
            var pool: Array[Particle] = []
            for i in 256:
                pool.append(Particle.new(i))
            for i in 100000:
                var slot := i % 256
                pool[slot] = Particle.new(pool[slot].x + 1)
            x = 0
            for item in pool:
                x += item.x
    position = Vector2(x, y)
