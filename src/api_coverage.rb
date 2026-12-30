require_relative "bindings"

module Spinel
  def coverage(api, selection = nil)
    ApiCoverage.new(api, selection || Selection.new(api, PROFILES.fetch(profile))).main
  end

  class ApiCoverage
    GROUPS = ["unsupported signal arguments", "unsupported argument", "unsupported return", "unsupported type",
              "default argument", "missing or incompatible getter", "missing or incompatible setter"]

    def initialize(api, selection)
      @targets, @helpers = selection.targets, selection.lookups
      @lookups = @helpers.values.to_set
      @enums = Spinel.named_types(api)
      @classes, @singletons = selection.classes, selection.singletons
      @totals, @reasons, @types, @gains = Array.new(4) { Hash.new(0) }
      @rows, @exclusions, @candidates, @counts = [], [], [], {}
    end

    def main
      names = @classes.keys.sort
      names.each { measure_class(@classes[it]) }
      names.each { describe(it) }
      lines = summary
      [lines.join("\n"), report(lines).join("\n") + "\n"]
    end

    def measure_class(cls)
      name = cls.fetch("name")
      selected = @targets.include?(name)
      singleton = @singletons.include?(name)
      methods, properties, skipped = Spinel.discover(cls, @enums, classes: @classes, enabled: selected ? @targets : nil, lookups: @lookups)
      signals, excluded = Spinel.discover_signals(cls, methods, properties, @lookups)
      skipped.concat(excluded)
      skipped.concat(Spinel.singleton_exclusions(name, signals)) if singleton
      @totals["classes"] += 1
      @totals["compatible"] += 1 if [methods, properties, signals].any?(&:any?)
      @totals["selected"] += 1 if selected
      counts = { "methods" => methods, "properties" => properties, "signals" => signals }.map do |key, members|
        declared = cls.fetch(key, [])
        @totals[key] += declared.size
        @totals["compatible_" + key] += members.size
        @totals["selected_" + key] += members.size if selected && !(key == "signals" && singleton)
        count_types(key, declared)
        "#{members.size}/#{declared.size}"
      end
      @exclusions.concat(skipped)
      skipped.each do |line|
        reason = line.split("): ", 2).last
        @reasons[GROUPS.find { reason.start_with?(it + " ") } || reason] += 1
      end
      @rows << format("%s %10s %12s %9s  %s", selected ? "*" : " ", *counts, name)
      conflicts = skipped.grep(/reserved|conflict/).map { it.split(" (").first }.uniq.sort
      @counts[name] = [methods.size + properties.size + (singleton ? 0 : signals.size), Spinel.enum_owners(methods), conflicts]
    end

    def describe(name)
      candidate = Candidate.new(name, @classes, @singletons, RETAINED)
      count, owners, conflicts = @counts[name]
      parents = (candidate.parents - %w[Node Object]).filter_map { @counts[it] }
      reason = candidate.reason
      reason = "no compatible members" if reason.empty? && count.zero? && parents.none? { it.first.positive? }
      status = if @targets.include?(name)
          "enabled"
        elsif !reason.empty?
          "deferred: " + reason
        else
          @gains[candidate.family] += count
          "outside selection" + (count.zero? ? " (inherited only)" : "")
        end
      parents.each { owners = owners | it[1] }
      headers = (owners | [name, *candidate.parents]).map { Spinel.header(it) }.uniq.sort
      receiver = candidate.receiver
      if receiver == "scene node"
        helper = @targets.include?(name) ? @helpers[name] : Spinel.lookup(name)
        receiver += " via " + (helper || "derived wrapper")
      end
      @candidates << "#{name}: #{candidate.family}, #{receiver}, runtime=#{candidate.runtime.to_s.capitalize}, #{status}; " \
      "ancestors=#{candidate.parents.join(",")} enums=#{owners.sort.join(",")} " \
      "headers=#{headers.join(",")} conflicts=#{conflicts.join(",")}"
    end

    def count_types(key, declared)
      declared.each do |member|
        if key == "properties"
          @types[member.fetch("type")] += 1
        else
          member.fetch("arguments", []).each { @types[it.fetch("type")] += 1 }
          @types[member.dig("return_value", "type")] += 1 if member.key?("return_value")
        end
      end
    end

    def summary
      lines = ["Godot class API coverage", "                     Eligible   Declared   Enabled"]
      %w[classes methods properties signals].each do |key|
        suffix = key == "classes" ? "" : "_" + key
        lines << format("%-19s %9d %10d %9d", key, @totals["compatible" + suffix], @totals[key], @totals["selected" + suffix])
      end
      lines << "Supported types: " + TYPES.keys.sort.join(", ") + " (plus named enums, flags and void returns)"
    end

    def ranked(counts)
      counts.sort_by { |key, n| [-n, key] }.map { |key, n| format("%7d  %s", n, key) }
    end

    def report(summary)
      types = @types.transform_keys { |name| (TYPES.key?(name) || @enums.key?(name) ? "+ " : "- ") + name }
      summary + [
        "", "Eligible means signature-compatible, before native compilation. Classes need at least one eligible member.",
        "Enabled counts the current generator targets. Inherited members are counted only on their declaring class.",
        "Signal signatures allow no arguments or one Node2D/Area2D. Runtime connections require an attached Node script.",
        "Property accessors also count as methods. Each exclusion records the first failing rule.",
        "", "Additional candidate declarations by receiver family (before compilation)", *ranked(@gains),
        "", "Candidates (runtime indicates core API availability, subject to platform support)", *@candidates,
        "", "Exclusions by reason", *ranked(@reasons),
        "", "Eligible/declared by class (* enabled)", "     Methods   Properties   Signals  Class", *@rows,
        "", "Type occurrences in method and signal arguments, explicit results and properties (+ method/property conversion)",
        *ranked(types),
        "", "Excluded members", *@exclusions,
      ]
    end
  end
end
