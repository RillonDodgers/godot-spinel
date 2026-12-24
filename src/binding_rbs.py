"""Render public signatures and the smaller set of verified Spinel pins."""

SCALARS = {"int": "Integer", "float": "Float", "bool": "bool", "String": "String",
           "StringName": "String", "void": "void"}


def declaration(name, arguments, result, optional=0):
    required = len(arguments) - optional
    args = ", ".join(("?" if i >= required else "") + arg for i, arg in enumerate(arguments))
    return f"    def {name}: ({args}) -> {result}"


def render(bindings, types, lookups, references, enums, pins=False):
    def ruby_type(kind):
        if kind in references:
            return kind + "?"
        if kind.startswith(("enum::", "bitfield::")):
            return "Integer"
        return SCALARS.get(kind, kind)


    lines = ["module Godot"]
    if not pins:
        lines.extend(["  class BlockSignal", "    def connect: () { (*untyped) -> untyped } -> BlockSignal", "  end"])
        for conv in types.values():
            if not conv.fields:
                continue
            kind = ruby_type(conv.component)
            lines.extend([f"  class {conv.native}", declaration("initialize", [kind] * len(conv.fields), "void")])
            for field in conv.fields:
                lines.extend([declaration(field, [], kind), declaration(field + "=", [kind], kind)])
            lines.append("  end")

    signatures = {}
    for owner, binding in bindings.items():
        methods = signatures.get(binding.parent, {}).copy()
        signatures[owner] = methods
        prefix = "self." if binding.singleton else ""
        body = []
        for method in binding.methods:
            sig = methods[method.name] = method.signature
            args = [ruby_type(kind) for kind in sig.arguments]
            result = ruby_type(sig.result)
            # Spinel pins accepted types. Only seed tested integer instance getters.
            if pins and (prefix or args or result != "Integer"):
                continue
            body.append(declaration(prefix + method.name, args, result, len(sig.defaults)))
        if not pins:
            for key, (getter, setter) in binding.properties.items():
                kind = ruby_type(methods[getter].result)
                if key != getter:
                    body.append(declaration(prefix + key, [], kind))
                if setter:
                    body.append(declaration(prefix + key + "=", [kind], "void"))
            for signal in binding.signals:
                body.append(declaration(signal, [], "BlockSignal"))
            if owner in ("Node", "SceneTree"):
                for target, name in lookups.items():
                    if target in bindings and not bindings[target].singleton:
                        body.append(declaration(name, ["String"], target + "?"))
        parent = f" < {binding.parent}" if binding.parent and not pins else ""
        if body or not pins:
            lines.extend([f"  class {owner}{parent}", *body, "  end"])
    if not pins:
        scopes = {name.split(".")[0] for name in enums if "." in name}
        for scope in sorted(scopes - bindings.keys()):
            lines.extend([f"  class {scope}", "  end"])
        for name, values in enums.items():
            lines.append("  module " + name.replace(".", "::"))
            lines.extend(f"    {value['name']}: Integer" for value in values)
            lines.append("  end")
    return "\n".join([*lines, "end", ""])
