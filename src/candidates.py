"""Receiver and native dependencies shared by discovery and selection."""
import re


def header(name):
    # Match godot-cpp's camel_to_snake, including its dimensional suffixes.
    name = re.sub(r"(.)([A-Z][a-z]+)", r"\1_\2", name)
    name = re.sub(r"([a-z0-9])([A-Z])", r"\1_\2", name)
    return name.replace("2_D", "2D").replace("3_D", "3D").lower() + ".hpp"


def lookup(name):
    return "get_" + re.sub(r"(?<!_)([23]d)", r"_\1", header(name)[:-4])


def ancestors(classes, name):
    chain = []
    while name in classes:
        name = classes[name].get("inherits")
        if not name:
            break
        if name in chain:
            raise ValueError(f"cyclic inheritance at {name}")
        chain.append(name)
    return chain


def enum_owners(methods):
    return {kind.split("::")[1].split(".")[0] for sig in methods.values()
            for kind in (*sig.arguments, sig.result)
            if kind.startswith(("enum::", "bitfield::")) and "." in kind}


class Candidate:
    def __init__(self, name, classes, singletons, retained):
        cls = classes[name]
        self.parents = ancestors(classes, name)
        chain = [name, *self.parents]
        self.reason = ""
        if name in singletons:
            self.family = "singleton"
            self.receiver = "class methods"
        elif "Node" in chain:
            self.family = next((base for base in ("Control", "Node2D", "Node3D") if base in chain), "Node")
            self.receiver = "scene node"
            if name == "Node":
                self.reason = "get_node uses a handwritten path receiver"
        elif cls.get("is_refcounted") or "RefCounted" in chain or name in retained:
            self.family = "retained resource"
            self.receiver = "attachment-owned Ref"
            if name not in retained:
                self.reason = "no retained conversion"
        else:
            self.family = "borrowed object"
            self.receiver = "instance ID"
            self.reason = "handwritten SceneTree lifecycle" if name == "SceneTree" else "no borrowed receiver"
        self.runtime = all(classes.get(base, {}).get("api_type", "core") == "core" for base in chain)
        if not self.runtime:
            self.reason = "editor-only API"
        if not re.fullmatch("[A-Z][A-Za-z0-9_]*", name) or name in ("BlockSignal", "ClassDB"):
            self.reason = "reserved or invalid class name"
        if name in ("JavaClassWrapper", "JavaScriptBridge"):
            self.reason = "platform-specific singleton"
        if self.parents and self.parents[-1] not in classes:
            self.runtime = False
            self.reason = "missing ancestor " + self.parents[-1]
