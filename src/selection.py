"""Resolve named batches once for the bridge, generator, editor and coverage."""
import os

if __package__:
    from .candidates import Candidate, ancestors, enum_owners, lookup
else:
    from candidates import Candidate, ancestors, enum_owners, lookup


# Lifecycle dispatch is independent of the set of child lookup helpers.
DEMO_LOOKUPS = ("Node2D", "Control", "Label", "Camera2D", "Sprite2D", "AnimatedSprite2D",
                "BaseButton", "Button", "Timer")
NODE_BASES = (*DEMO_LOOKUPS, "CharacterBody2D", "Area2D")
BASES = (*NODE_BASES, "SceneTree")
RETAINED = ("KinematicCollision2D", "Texture2D")
DEMO = (*NODE_BASES, "CanvasItem", "CollisionObject2D", "PhysicsBody2D", "Input", "Engine", *RETAINED)
BRIDGE = ("ScriptLanguageExtension", "ScriptExtension", "ResourceFormatLoader", "ResourceFormatSaver",
          "ResourceLoader", "ResourceSaver", "EngineDebugger", "FileAccess", "ProjectSettings", "OS",
          "PackedScene", "Window", *BASES)
FAMILIES = {
    "meters": ("ProgressBar", "ColorRect"),
    "geometry": ("Polygon2D", "RayCast2D"),
    "widgets": ("Range+", "Container+", "BaseButton+", "TextureRect", "Panel", "LineEdit", "Separator+"),
    "world": ("PhysicsBody2D+", "Light2D+", "CollisionShape2D", "CollisionPolygon2D", "Line2D",
              "Path2D", "PathFollow2D", "Marker2D", "VisibleOnScreenNotifier2D+", "RemoteTransform2D",
              "ShapeCast2D", "AudioStreamPlayer2D", "LightOccluder2D", "Parallax2D"),
    "services": ("Time", "Performance", "Geometry2D", "InputMap", "TranslationServer", "AudioServer"),
}
PROFILES = {
    "demo": (),
    "ui": ("meters",),
    "probe": ("meters", "geometry"),
    "expanded": tuple(FAMILIES),
}


def profile():
    name = os.environ.get("SPINEL_PROFILE", "demo")
    if name not in PROFILES:
        raise ValueError(f"Unknown SPINEL_PROFILE {name!r}, choose from {list(PROFILES)}")
    return name


class Selection:
    def __init__(self, api, families=(), required=DEMO):
        self.classes = {cls["name"]: cls for cls in api["classes"]}
        self.singletons = {item["type"] for item in api.get("singletons", [])}
        self.targets = list(required)
        self.lookups = {}
        self.headers = set()
        for family in families:
            for name in FAMILIES[family]:
                if name.endswith("+"):
                    root = name[:-1]
                    self.add(root)
                    for child in sorted(self.classes):
                        if root in ancestors(self.classes, child) and self.classes[child].get("api_type", "core") == "core":
                            self.add(child)
                else:
                    self.add(name)
        for name in self.targets:
            if name not in self.classes:
                raise ValueError(f"missing class {name}")
            # Keep the original public helpers. Every additional node is reachable by path.
            if name not in self.singletons and (name in DEMO_LOOKUPS or
                                                (name not in DEMO and "Node" in ancestors(self.classes, name))):
                key = lookup(name)
                if key in self.lookups.values():
                    raise ValueError(f"conflicting lookup {key}")
                self.lookups[name] = key
            self.headers.add(name)

    def add(self, name):
        if name in self.targets:
            return
        if name not in self.classes:
            raise ValueError(f"missing class {name}")
        candidate = Candidate(name, self.classes, self.singletons, RETAINED)
        if candidate.reason:
            raise ValueError(f"{name}: {candidate.reason}")
        if candidate.receiver == "scene node":
            for parent in reversed(candidate.parents):
                if parent != "Node" and "Node" in ancestors(self.classes, parent):
                    self.add(parent)
        self.targets.append(name)

    def dependencies(self, methods):
        self.headers.update(enum_owners(methods))

    def native(self, bridge=BRIDGE):
        enabled = self.headers.union(bridge)
        for name in sorted(enabled):
            enabled.update(ancestors(self.classes, name))
        missing = enabled.difference(self.classes)
        if missing:
            raise ValueError(f"missing native dependencies: {sorted(missing)}")
        for name in sorted(enabled):
            if self.classes[name].get("api_type", "core") != "core":
                raise ValueError(f"editor-only native dependency: {name}")
        return {"enabled_classes": sorted(enabled)}
