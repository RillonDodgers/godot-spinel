"""Measure declared API compatibility separately from native build selection."""
from collections import Counter

if __package__:
    from .selection import Selection, PROFILES, profile
    from .candidates import Candidate, enum_owners, header, lookup
    from .bindings import RETAINED, TYPES, discover, discover_signals, named_types, singleton_exclusions
else:
    from selection import Selection, PROFILES, profile
    from candidates import Candidate, enum_owners, header, lookup
    from bindings import RETAINED, TYPES, discover, discover_signals, named_types, singleton_exclusions


def exclusion_group(reason):
    for prefix in ("unsupported signal arguments", "unsupported argument", "unsupported return", "unsupported type",
                   "default argument", "missing or incompatible getter", "missing or incompatible setter"):
        if reason.startswith(prefix + " "):
            return prefix
    return reason


def ranked(counts):
    return [f"{count:7}  {key}" for key, count in sorted(counts.items(), key=lambda x: (-x[1], x[0]))]

class ApiCoverage:
    def __init__(self, api, selection):
        self.targets = selection.targets
        self.helpers = selection.lookups
        self.lookups = set(selection.lookups.values())
        self.enums = named_types(api)
        self.classes = selection.classes
        self.singletons = selection.singletons
        self.totals = Counter()
        self.reasons = Counter()
        self.types = Counter()
        self.rows = []
        self.exclusions = []
        self.candidates = []
        self.gains = Counter()
        self.counts = {}

    def main(self):
        for cls in sorted(self.classes.values(), key=lambda item: item["name"]):
            self.measure_class(cls)
        for name in sorted(self.classes):
            self.describe(name)
        summary = self.summary()
        report = self.report(summary)
        return "\n".join(summary), "\n".join(report) + "\n"

    def measure_class(self, cls):
        name = cls["name"]
        enabled = self.targets if name in self.targets else None
        methods, properties, skipped = discover(cls, self.enums, self.classes, enabled, self.lookups)
        signals, excluded_signals = discover_signals(cls, methods, properties, self.lookups)
        skipped.extend(excluded_signals)
        if name in self.singletons:
            skipped.extend(singleton_exclusions(name, signals))
        selected = name in self.targets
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

        self.counts[name] = (len(methods) + len(properties) + (0 if name in self.singletons else len(signals)),
                             enum_owners(methods), sorted({line.split(" (")[0] for line in skipped
                                                           if "reserved" in line or "conflict" in line}))

    def describe(self, name):
        candidate = Candidate(name, self.classes, self.singletons, RETAINED)
        count, owners, conflicts = self.counts[name]
        inherited = any(self.counts[parent][0] for parent in candidate.parents
                        if parent in self.counts and parent not in ("Node", "Object"))
        reason = candidate.reason
        if not reason and not (count or inherited):
            reason = "no compatible members"
        if name in self.targets:
            status = "enabled"
        elif reason:
            status = "deferred: " + reason
        else:
            status = "outside selection" + (" (inherited only)" if not count else "")
            self.gains[candidate.family] += count
        for parent in candidate.parents:
            if parent in self.counts and parent not in ("Node", "Object"):
                owners = owners | self.counts[parent][1]
        headers = {header(owner) for owner in (owners | {name, *candidate.parents})}
        receiver = candidate.receiver
        if receiver == "scene node":
            helper = self.helpers.get(name) if name in self.targets else lookup(name)
            receiver += " via " + (helper or "derived wrapper")
        self.candidates.append(
            f"{name}: {candidate.family}, {receiver}, runtime={candidate.runtime}, {status}; "
            f"ancestors={','.join(candidate.parents)} enums={','.join(sorted(owners))} "
            f"headers={','.join(sorted(headers))} conflicts={','.join(conflicts)}")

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
            "", "Additional candidate declarations by receiver family (before compilation)", *ranked(self.gains),
            "", "Candidates (runtime indicates core API availability, subject to platform support)", *self.candidates,
            "", "Exclusions by reason", *ranked(self.reasons),
            "", "Eligible/declared by class (* enabled)", "     Methods   Properties   Signals  Class", *self.rows,
            "", "Type occurrences in method and signal arguments, explicit results and properties (+ method/property conversion)",
            *ranked({('+' if name in TYPES or name in self.enums else '-') + ' ' + name: n for name, n in self.types.items()}),
            "", "Excluded members", *self.exclusions,
        ]

def coverage(api, selection=None):
    return ApiCoverage(api, selection or Selection(api, PROFILES[profile()])).main()
