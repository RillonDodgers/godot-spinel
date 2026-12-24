# Milestone 9 proposal — Expand Godot API coverage

The goal is to follow ordinary Godot 4.8 tutorials and write the gameplay in Ruby without adding custom native glue for each new feature.

Start with **Control and typed child lookup**. The existing counter can exercise Control directly. The platformer already has a Camera2D and a score Label. Getting those children into Ruby with the right methods is the first obstacle to using a wider set of bindings. Keep live instance migration (8.3.3) deferred.

## What coverage predicts

Running `./build.sh --coverage` at `60fe6f4` reproduced the counts from `a645975`. The generator counts inherited members once on the declaring class. Property accessors also count as methods.

| Godot 4.8 API | Declared | Eligible | Enabled |
| --- | ---: | ---: | ---: |
| Classes | 1,069 | 720 | 8 |
| Methods | 17,205 | 9,089 | 260 |
| Properties | 4,270 | 2,649 | 61 |
| Signals | 518 | 251 | 10 |

Each estimate below starts from the same baseline.

| Independent change | Additional methods on the eight targets | Additional eligible methods across Godot |
| --- | ---: | ---: |
| Accept enum signatures and integer defaults | 30 | 1,554 |
| Accept bitfield signatures and integer defaults | 1 | 78 |
| Accept both together | 31 | 1,642 |
| Accept Rect2 | 2 | 51 |
| Accept Transform2D | 11 | 44 |

These are discovery estimates before compilation. To reproduce them, rerun `discover` over the local extension API with the indicated types temporarily included in `TYPES`, using the integer literal rule for enum and bitfield defaults. Keep all other checks intact. The report lists only the first rejection, so counting rejection lines misses signatures with multiple blockers.

Enums and flags have the largest effect across the engine among these conversions. For the demo, enabling **Control, Label, Camera2D and Sprite2D** with existing conversions would expose up to **198 more methods and 64 properties**. Their individual counts are 104/25, 31/12, 42/17 and 21/10 respectively. Adding enums and flags after those classes would unlock another 60 methods on those four alone. Neither projection guarantees a usable receiver or a working signal connection.

## Implementation order and acceptance checks

### 9.1 — Use scene children from Ruby

Enable Control first. It is already a script base and in the native build profile. Verify `set_size` and `custom_minimum_size` on the counter. Then generate typed child lookup for Label, Camera2D and Sprite2D and expand the profile as needed. Today `get_node` stores a path and `get_node_2d` falls back to a plain Node2D. Resolve relative to the caller, check the native class and ID, and reuse attached Ruby instances without resetting their connections. Keep the existing helpers working. Pass when compiled Ruby updates the score via Label's generated `set_text`, changes camera zoom and flips a sprite in a test scene. Test missing, wrong-type and freed children. Avoid adding C glue per class. Keep the reserved `text` helper and indexed camera limits out of the projected gains.

### 9.2 — Generate named enums, then flags

Preserve the exact Godot type through discovery and C++ emission. Generate scoped Ruby constants, support numeric defaults and check mask width. Godot describes `motion_mode` as an int property with enum accessors. Accept that pairing only when the accessors agree on the enum. Accepting enum methods alone adds zero properties on the eight targets. Round-trip CharacterBody2D motion mode and Input mouse mode, check a key by name and test combined mouse button flags. Keep mismatched accessors excluded.

### 9.3 — Complete a small interactive scene

Add AnimatedSprite2D and support the empty StringName default that currently excludes `play`. Add Timer and a button using BaseButton. Separate the signal source from the attached script that owns the Ruby block. Today only the attached owner can emit into its own slots. Pass when pressing a child button starts an animation and a child timer stops it exactly once, including after scene replacement. Free either endpoint first and verify cleanup.

### 9.4 — Add Rect2, then Transform2D

Use viewport bounds to clamp a player and `region_rect` to select part of a sprite sheet. Round-trip a translated, rotated and scaled Node2D transform, preserving independent copies. Check inherited accessors explicitly. Node2D declares transform setters while CanvasItem supplies getters, so class-local property discovery misses them even with conversion support.

### 9.5 — Generate and validate `bindings.rbs`

Emit from the same validated signatures as Ruby and C++. Compare inheritance, optional parameters, singleton methods, properties and typed lookup against generated Ruby. Check what pinned Spinel actually imports with `--rbs` and compile positive and contradictory examples. Spinel drops unsupported signatures and pins accepted ones. Enable compiler consumption only for verified mappings. Move a focused signature test into 9.1 if inference blocks typed lookup.

### 9.6 — Generalize object references and resource ownership

Extend borrowed node IDs to nullable object arguments and results separately from retained RefCounted resources. Verify a collision result and a texture assigned to a sprite survive the intended lifetimes. Test nulls, wrong types, GC, release on scene teardown and repeated module replacement before broadening the class set.

## Verification

For each step, record the coverage delta, add generator tests for accepted and rejected cases, and run a [headless compiled Ruby scenario](../README.md#run-the-tests) that checks observable Godot state. Preserve the counter, movement and platformer checks. Verify unchanged builds and run reload and macOS export checks when bridge or lifetime behavior changes.

## Performance follow-ups

See the [benchmark report](../benchmarks/README.md) for the baseline. Measure vector boxing and allocation separately from native calls, investigate reusable results while preserving independent return values, and profile signal fan-out and rendered frame pacing.
