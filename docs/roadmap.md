# Milestone 13 — Godot collections and Variant

Let Ruby gameplay scripts edit paths, iterate over child nodes and exchange structured data with Godot through generated bindings.

**Next up · 13.1** Measure which conversions unlock the most usable API. Use the results and implementation dependencies to confirm or reorder steps 13.2–13.5.

## 13.1 — Rank coverage gains

Extend [coverage discovery](../src/api_coverage.rb) to model each conversion alone and in combination. Count newly eligible methods and properties once per declaration. Separate gains on accessible receivers from those requiring more bindings.

**Pass when** `mise run coverage` produces a deterministic ranking for both profiles, names representative APIs and explains remaining blockers without changing the enabled API.

## 13.2 — Packed arrays

Start with `PackedVector2Array` and `PackedStringArray`. Convert Ruby arrays in both directions and document copy semantics.

**Pass when** compiled Ruby can update a Line2D path and round-trip strings. Verify native values, empty arrays, Unicode, independent copies and invalid elements.

## 13.3 — Typed arrays

Support typed collections, starting with `Array[Node]` returned by `get_children`. Preserve script identity and borrowed node lifetimes.

**Pass when** Ruby can iterate over children in scene order, recognize attached scripts and handle empty results. Test wrong types and freed nodes across GC and scene replacement.

## 13.4 — Variant conversion

Define an explicit conversion table for `nil`, booleans, integers, floats, strings and supported Godot values. Specify how unsupported values fail.

**Pass when** each supported type round-trips through a real Godot API. Unsupported values raise a clear error without leaking references or silently changing types.

## 13.5 — Dictionaries and mixed collections

Map Godot dictionaries to Ruby hashes and support mixed arrays through the Variant conversions. Define key types, nesting limits and cycle handling.

**Pass when** Ruby and Godot agree on nested values, empty collections, missing keys and explicit `nil`. Test invalid keys, cycles and cleanup after conversion errors.

## 13.6 — Demo and verification

Build a small Ruby scene that draws a path, visits child nodes and exchanges structured data with Godot. Check generated Ruby and RBS agreement for both profiles.

**Pass when** the [regression suite](../README.md#run-the-tests) passes and the report compares coverage, [compile and reload latency](../benchmarks/compilation.md), [runtime cost and allocations](../benchmarks/README.md) for representative collection sizes.

## Later work

- Extend object lifetimes, resource loading and signal arguments.
- Add 3D math and gameplay bindings.
- Broaden Spinel signature imports and improve Ruby debugging and editor tooling.
- Add Windows and Linux export templates separately from editor packages.
- Investigate safe Windows live reload and module teardown.
- Verify macOS distribution signing, notarization and additional host architectures.
- Profile vector allocation, signal fan-out and rendered frame pacing.
- Keep live instance migration deferred.
