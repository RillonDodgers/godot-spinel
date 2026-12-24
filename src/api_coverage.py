"""Measure declared API compatibility separately from native build selection."""
from collections import Counter

if __package__:
    from .bindings import TARGETS, TYPES, discover
else:
    from bindings import TARGETS, TYPES, discover


def exclusion_group(reason):
    for prefix in ("unsupported argument", "unsupported return", "unsupported type",
                   "default argument", "missing or incompatible getter", "missing or incompatible setter"):
        if reason.startswith(prefix + " "):
            return prefix
    return reason


def ranked(counts):
    return [f"{count:7}  {key}" for key, count in sorted(counts.items(), key=lambda x: (-x[1], x[0]))]


def coverage(api):
    totals, reasons, types = Counter(), Counter(), Counter()
    rows, exclusions = [], []
    for cls in sorted(api["classes"], key=lambda c: c["name"]):
        name = cls["name"]
        methods, properties, skipped = discover(cls)
        selected = name in TARGETS
        totals["classes"] += 1
        totals["compatible"] += bool(methods or properties)
        totals["selected"] += selected
        counts = []
        for key, members in (("methods", methods), ("properties", properties)):
            declared = cls.get(key, [])
            totals[key] += len(declared)
            totals["compatible_" + key] += len(members)
            if selected:
                totals["selected_" + key] += len(members)
            counts.append(f"{len(members)}/{len(declared)}")
            for member in declared:
                if key == "properties":
                    types[member["type"]] += 1
                else:
                    types.update(a["type"] for a in member.get("arguments", []))
                    if "return_value" in member:
                        types[member["return_value"]["type"]] += 1
        exclusions.extend(skipped)
        reasons.update(exclusion_group(line.split("): ", 1)[1]) for line in skipped)
        rows.append(f"{'*' if selected else ' '} {counts[0]:>10} {counts[1]:>12}  {name}")

    summary = ["Godot class API coverage", "                     Eligible   Declared   Enabled"]
    for key in ("classes", "methods", "properties"):
        suffix = "" if key == "classes" else "_" + key
        summary.append(f"{key:19} {totals['compatible'+suffix]:9} {totals[key]:10} {totals['selected'+suffix]:9}")
    summary.append("Supported types: " + ", ".join(sorted(TYPES)) + " (plus void returns)")
    report = summary + [
        "", "Eligible means signature-compatible, before native compilation. Classes need at least one eligible member.",
        "Enabled counts the current generator targets. Inherited members are counted only on their declaring class.",
        "Property accessors also count as methods. Each exclusion records the first failing rule.",
        "", "Exclusions by reason", *ranked(reasons),
        "", "Eligible/declared by class (* enabled)", "     Methods   Properties  Class", *rows,
        "", "Type occurrences in arguments, explicit results and properties (+ supported)",
        *ranked({('+' if name in TYPES else '-') + ' ' + name: n for name, n in types.items()}),
        "", "Excluded members", *exclusions,
    ]
    return "\n".join(summary), "\n".join(report) + "\n"
