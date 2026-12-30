# Godot Spinel roadmap

The two milestones each end in one prerelease. Conventional commits divide the work within a milestone.

## 1.0.0-alpha.2 · Runtime node API

The [coverage report](coverage.md) accounts for Node, its 267 runtime descendants, their declared members and exclusions. The public API includes construction, concrete object lookup, compatible ancestor scripts, Ruby overrides with native `super`, native property access, multi-argument signals and the supporting types. The [addon guide](addon.md) covers migration from typed helpers.

The [generator and bridge](architecture.md#binding-generation) share a catalog. Build-time Ruby assertions check the node inventory. Focused integration checks cover script identity, value conversion, resource retention, detached hierarchies, reload and the packaged API. API coverage measures availability. It does not certify every engine behavior.

## 1.0.0-alpha.3 · Correctness

- Generate safe getter, setter and method round trips by binding rule. Compare results with independent Godot observations. Isolate calls that mutate global state or depend on a renderer, device or running scene.
- Check numeric boundaries, malformed values, Unicode, nested collections, enum and bitfield semantics, omitted arguments and signal reentrancy. Add focused fixtures for distinct failures.
- Stress cross-script identity, borrowed and detached hierarchies, ownership changes from Godot, resource counts, long sessions and reload. Track leaks and stale IDs.
- Keep failed cases independently reproducible. Compare cold builds, small edits and full suite times against the alpha.2 measurements. Investigate regressions before expanding the matrix.

## Release checks

Run `mise run coverage` and `mise run feedback`. Aim for warm medians under 5 seconds for unit tests and 15 seconds for a targeted integration edit. Record cold results separately. Set the SDK version, run `mise run test` and `mise run test-package`, and review all skips. Follow the [packaging guide](packaging.md) to tag the tested commit. Verify the prerelease and all three archives and checksums.
