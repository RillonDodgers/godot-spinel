"""Measure declared API compatibility separately from native build selection."""
from collections import Counter

if __package__:
    from .bindings import TARGETS, TYPES, discover, discover_signals, named_types
else:
    from bindings import TARGETS, TYPES, discover, discover_signals, named_types


def exclusion_group(reason):
    for prefix in ("unsupported signal arguments", "unsupported argument", "unsupported return", "unsupported type",
                   "default argument", "missing or incompatible getter", "missing or incompatible setter"):
        if reason.startswith(prefix + " "):
            return prefix
    return reason


def ranked(counts):
    return [f"{count:7}  {key}" for key, count in sorted(counts.items(), key=lambda x: (-x[1], x[0]))]

class ApiCoverage:
    def __init__(self, api):
        self.enums = named_types(api)
        self.classes = {cls["name"]: cls for cls in api["classes"]}
        self.singletons = {entry["type"] for entry in api.get("singletons", [])}
        self.totals = Counter()
        self.reasons = Counter()
        self.types = Counter()
        self.rows = []
        self.exclusions = []

    def main(self):
        for cls in sorted(self.classes.values(), key=lambda item: item["name"]):
            self.measure_class(cls)
        summary = self.summary()
        report = self.report(summary)
        return "\n".join(summary), "\n".join(report) + "\n"

    def measure_class(self, cls):
        name = cls["name"]
        methods, properties, skipped = discover(cls, self.enums, self.classes, TARGETS if name in TARGETS else None)
        signals, excluded_signals = discover_signals(cls, methods, properties)
        skipped.extend(excluded_signals)
        selected = name in TARGETS
        self.totals["classes"] += 1
        self.totals["compatible"] += bool(methods or properties or signals)
        self.totals["selected"] += selected
        counts = []
        for key, members in (("methods", methods), ("properties", properties), ("signals", signals)):
            declared = cls.get(key, [])
            self.totals[key] += len(declared)
            self.totals["compatible_" + key] += len(members)
            if selected and (key != "signals" or name not in self.singletons):
                self.totals["selected_" + key] += len(members)
            counts.append(f"{len(members)}/{len(declared)}")
            self.count_types(key, declared)
        self.exclusions.extend(skipped)
        self.reasons.update(exclusion_group(line.split("): ", 1)[1]) for line in skipped)
        self.rows.append(f"{'*' if selected else ' '} {counts[0]:>10} {counts[1]:>12} {counts[2]:>9}  {name}")

    def count_types(self, key, declared):
        for member in declared:
            if key == "properties":
                self.types[member["type"]] += 1
            else:
                self.types.update(a["type"] for a in member.get("arguments", []))
                if "return_value" in member:
                    self.types[member["return_value"]["type"]] += 1

    def summary(self):
        totals = self.totals
        summary = ["Godot class API coverage", "                     Eligible   Declared   Enabled"]
        for key in ("classes", "methods", "properties", "signals"):
            suffix = "" if key == "classes" else "_" + key
            summary.append(f"{key:19} {totals['compatible'+suffix]:9} {totals[key]:10} {totals['selected'+suffix]:9}")
        summary.append("Supported types: " + ", ".join(sorted(TYPES)) + " (plus named enums, flags and void returns)")
        return summary

    def report(self, summary):
        return summary + [
            "", "Eligible means signature-compatible, before native compilation. Classes need at least one eligible member.",
            "Enabled counts the current generator targets. Inherited members are counted only on their declaring class.",
            "Signal signatures allow no arguments or one Node2D/Area2D. Runtime connections require an attached Node script.",
            "Property accessors also count as methods. Each exclusion records the first failing rule.",
            "", "Exclusions by reason", *ranked(self.reasons),
            "", "Eligible/declared by class (* enabled)", "     Methods   Properties   Signals  Class", *self.rows,
            "", "Type occurrences in method and signal arguments, explicit results and properties (+ method/property conversion)",
            *ranked({('+' if name in TYPES or name in self.enums else '-') + ' ' + name: n for name, n in self.types.items()}),
            "", "Excluded members", *self.exclusions,
        ]

def coverage(api):
    return ApiCoverage(api).main()
