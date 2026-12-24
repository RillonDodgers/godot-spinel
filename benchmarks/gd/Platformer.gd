class_name Platformer
extends Node2D

@export var platform_spacing := 250
@export var platform_height := 108
@export var platforms_per_section := 4
@export var score_prefix := ""
var sections: Dictionary[int, Node2D] = {}
var collected: Dictionary[int, bool] = {}
var center := -1
var score := 0
var displayed := -1
@onready var player: PlatformPlayer = $Player

func _ready() -> void:
    stream(0)

func _physics_process(_delta: float) -> void:
    var next := int(player.position.x / 1280)
    if next != center:
        stream(next)
    if displayed != score:
        displayed = score
        ($HUD/Score as Label).text = score_prefix + str(score)

func collect(key: int, value: int) -> void:
    if not collected.has(key):
        collected[key] = true
        score += value

func stream(next: int) -> void:
    for i in range(center - 2, center + 3):
        if sections.has(i) and absi(i - next) > 2:
            sections[i].queue_free()
            sections.erase(i)
    for i in range(next - 2, next + 3):
        if i >= 0 and not sections.has(i):
            build_section(i)
    center = next

func spawn(parent: Node, path: String, title: String, pos: Vector2) -> Node2D:
    var scene: PackedScene = load("res://" + path + ".tscn")
    var child := scene.instantiate() as Node2D
    child.name = title
    child.position = pos
    parent.add_child(child)
    return child

func build_section(index: int) -> void:
    var section := spawn(self, "section", "Section%d" % index, Vector2(index * 1280, 0))
    sections[index] = section
    var seed := index * 7919 % 101
    var count := clampi(platforms_per_section, 0, 6)
    var spacing := clampi(platform_spacing, 164, 825 / maxi(1, count - 1))
    for step in count:
        var x := 340 + step * spacing + seed * (step + 1) % 31
        var height := clampi(platform_height, 60, 220) + seed * (step + 3) % 24
        if seed % 3 == 0:
            if step == 1 or step == 3: height += 102
            if step == 2: height += 204
        elif seed % 3 == 1:
            if step == 1 or step == 2: height += 102
        else:
            if step == 2: height += 102
            if step == 3: height += 204
        spawn(section, "platform", "Platform%d" % step, Vector2(x, 540 - height))
        if not collected.has(index * 1280 + x):
            spawn(section, "coin", "Coin%d" % step, Vector2(x, 496 - height))
    spawn(section, "hazard", "Hazard", Vector2(800 + seed, 520))
