# Milestone 10 — Automate Godot API expansion

**Next up · 10.1** Make it possible to enable a family of Godot classes through one selection policy. Start with 2D gameplay and UI classes that Ruby can already reach through the scene tree. Keep the [Milestone 9](#milestone-9--expand-godot-api-coverage) bindings working throughout.

## Starting point

Run `./build.sh --coverage` and inspect `build/coverage.txt`. The Godot 4.8 baseline after Milestone 9 is below. The last column measures the gap between compatible signatures and enabled bindings. Compilation, receiver access and lifetime tests can narrow that gap.

| API | Declared | Eligible | Enabled | Eligible but disabled |
| --- | ---: | ---: | ---: | ---: |
| Classes | 1,069 | 782 | 18 | 764 |
| Methods | 17,205 | 11,112 | 702 | 10,410 |
| Properties | 4,270 | 3,280 | 198 | 3,082 |
| Signals | 518 | 251 | 30 | 221 |

## Implementation order and acceptance checks

### 10.1 — Generate a candidate report

Extend [coverage discovery](../src/api_coverage.py) to classify each candidate by inheritance, runtime availability and how Ruby obtains the receiver. Distinguish scene nodes, singletons, borrowed objects and retained resources. List required ancestors, enum owners, native headers, name conflicts and reasons for deferral. Rank families by additional usable members, counting inherited declarations once.

**Pass when** the report is deterministic under reordered API input, preserves the baseline enabled totals and explains why each candidate is included or deferred. Add synthetic tests for missing dependencies, inherited-only classes, reserved names and unavailable receivers. Leave the default build unchanged in this step.

### 10.2 — Drive generation and native compilation from one selection

Replace the duplicated class lists in [the generator](../src/bindings.py) and [native profile](../src/profile.json) with one resolved selection. Preserve the bridge’s required native classes. Generate the build profile before godot-cpp runs, including ancestors and enum dependencies. Feed the same selection into coverage, Ruby, C++, RBS and typed lookup. Keep script attachment eligibility separate from lookup eligibility.

**Pass when** the original 18 targets build with unchanged public behavior, one selection change updates every affected output, and an unchanged build regenerates and recompiles nothing. Test additions, removals, naming collisions and cache invalidation.

### 10.3 — Prove the first UI and 2D batches

Start with `Range`, `ProgressBar` and `ColorRect`. Then try `Polygon2D` and `RayCast2D`. The current report projects 78 additional methods and 32 properties across these five classes. Recalculate after resolving dependencies and record exclusions. Avoid handwritten native glue per class.

**Pass when** compiled Ruby updates a progress bar through inherited Range accessors, changes a ColorRect and a Polygon2D, and detects a known obstacle with a RayCast2D. Verify native state independently in Godot. Exercise wrong-type and freed receivers, GC and scene replacement. Check that generated Ruby and RBS agree.

### 10.4 — Expand by family and measure the cost

Use the report to select larger batches of runtime UI nodes, 2D nodes and singletons. Keep unsupported classes and members visible with specific reasons. Add a repeatable expanded build alongside the small demo build while measuring clean and unchanged build time, gameplay edit time, binary size and memory. Record which families pass before changing the default selection.

**Pass when** a new family can be selected, compiled, exercised and removed without editing individual wrappers. Publish measured coverage deltas, remaining blockers and build costs for both selections. Run the [regression suite](../README.md#run-the-tests), including RBS checks, reload, automatic reload and macOS export. Preserve the verified Spinel signature subset and resource ownership rules.

## Follow-up work

Use the remaining exclusions to prioritize Variant, arrays, dictionaries, packed arrays, additional object lifetimes, richer signal arguments and 3D math. Track broader Spinel signature imports, debugging and export platforms separately. Live instance migration (8.3.3) remains deferred.

# Milestone 9 — Expand Godot API coverage

The goal is to follow ordinary Godot 4.8 tutorials and write the gameplay in Ruby without adding custom native glue for each new feature.

**9.1 through 9.6 are implemented.** Live instance migration (8.3.3) remains deferred.

## Measured coverage

Each row shows the enabled total and change from the preceding step on Godot 4.8. The final discovery pass found 782 eligible classes, 11,112 methods, 3,280 properties and 251 signals across the engine.

| Step | Classes | Methods | Properties | Signals |
| --- | ---: | ---: | ---: | ---: |
| Baseline | 8 | 260 | 61 | 10 |
| 9.1 Typed children | 12 (+4) | 458 (+198) | 125 (+64) | 21 (+11) |
| 9.2 Enums and flags | 12 | 549 (+91) | 159 (+34) | 21 |
| 9.3 Interactive scene | 16 (+4) | 644 (+95) | 193 (+34) | 30 (+9) |
| 9.4 Rect2 and Transform2D | 16 | 663 (+19) | 196 (+3) | 30 |
| 9.5 RBS | 16 | 663 | 196 | 30 |
| 9.6 Object references | 18 (+2) | 702 (+39) | 198 (+2) | 30 |

## Original coverage projections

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

The reserved `text` helper and indexed camera limits remain excluded. Reserving `get_label` for typed lookup removes three methods and two properties from the engine-wide eligible counts (9,086 and 2,647 at this step). None are on enabled classes.

The counter checks `set_size`, `get_size` and `custom_minimum_size`. The platformer updates its score through `get_label("HUD/Score").set_text(...)`. The compiled bindings test checks camera zoom, sprite flipping, label text, relative paths, script identity, signal connections and missing, wrong-type and freed children. See the [test commands](../README.md#run-the-tests).

### 9.2 — Generate named enums, then flags

The generator preserves the named type in C++ and emits scoped Ruby constants. Integer property accessors must agree on the enum or flag type. Tests cover numeric defaults, 64-bit flag width, mismatched accessors, CharacterBody2D motion mode, named keys and combined mouse flags. Headless Godot always reports visible mouse mode, so `check_mouse.rb` verifies a change and restoration using a native display.

### 9.3 — Complete a small interactive scene

[AnimationPanel](../demo/animation.rb) connects a child BaseButton and Timer to an attached Ruby owner. AnimatedSprite2D accepts the empty StringName default for `play`. The test sends a mouse click, observes the frame advance and checks exactly one stop on each of two scene instances. It checks disconnection with the source leaving first and with the owner detached first.

### 9.4 — Add Rect2, then Transform2D

The compiled bindings scenario clamps a player to viewport bounds and selects the second tile of a sprite sheet. It reads inherited CanvasItem getters through Node2D transform properties and verifies independent copies of a translated, rotated and scaled transform.

### 9.5 — Generate and validate `bindings.rbs`

The build emits full RBS and a separate compiler input for integer instance getters. [Signature checks](../tests/check_rbs.py) compare Ruby declarations and exercise positive, contradictory and ignored imports with the pinned Spinel compiler.

### 9.6 — Generalize object references and resource ownership

Node and Control use checked borrowed IDs. KinematicCollision2D and Texture2D use attachment-owned references with optional early release. [ResourceProbe](../demo/resource_probe.rb) checks nulls, wrong types, GC, collision data and texture assignment. The reload test verifies release with a weak reference during repeated module replacements. Other object types remain excluded pending lifetime tests.

## Verification

See [Run the tests](../README.md#run-the-tests) for generator checks, unchanged builds, headless gameplay, the native mouse test, reload and macOS export.

## Performance follow-ups

See the [benchmark report](../benchmarks/README.md) for the baseline. Measure vector boxing and allocation separately from native calls, investigate reusable results while preserving independent return values, and profile signal fan-out and rendered frame pacing.
