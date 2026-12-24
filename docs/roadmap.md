# Milestone 12 — Compilation performance and scalability

**12.1–12.4 complete on Apple Silicon.** The [compilation report](../benchmarks/compilation.md) covers editor and release builds, memory, binary size, API coverage and Play latency. Run `mise exec -- python3 -B -m benchmarks.profiles` after the first build.

The initial six-edit baseline reproduced the [Milestone 10 gap](#build-cost). Moving from 18 to 93 classes added 974 ms per gameplay edit, including 948 ms in Spinel. Selecting wrappers from project sources brought the gap down to 53 ms. The eight-script demo and expanded projects reached the first tick of the replacement scene in a median 785 and 795 ms respectively. The full Ruby API, RBS and native ABI stay available. Both profiles skip generation, compilation and linking on unchanged builds.

The display-enabled suite passed, including reload recovery, native ownership checks and macOS exports. The [cache checks](../tests/check_iteration.py) also compare script changes with clean builds. Live instance migration remains deferred. Linux was not measured.

## Original implementation plan

### 12.1 — Establish a repeatable baseline

Measure clean builds, unchanged builds, gameplay edits, helper edits and Inspector default changes for both profiles. Separate binding generation, godot-cpp, Spinel, native compilation, linking and scene restart. Record compiler peak memory separately from Godot's runtime memory.

**Pass when** one command produces comparable results with tool versions, machine details, cache state, sample counts, median and p95 edit latency.

### 12.2 — Reduce the cost of gameplay edits

Profile how much work Spinel repeats for unchanged bindings. Investigate reuse or smaller compiler inputs while preserving the selected Ruby API, RBS and native ABI. The pinned compiler rejects combining `--incremental` with `--ext-init`.

**Pass when** repeated measurements show a lower median expanded edit time and a smaller gap between profiles without slowing the demo beyond measured run-to-run variation. Unchanged builds must skip generation, compilation and linking.

### 12.3 — Test scaling and cache invalidation

Vary binding count and gameplay script count independently in disposable projects. Exercise additions, deletions, renames, profile switches, failed builds and overlapping saves. Compare incremental results with clean builds.

**Pass when** the report shows where time and memory grow, gameplay-only edits reuse the bridge, and every change produces the same observable behavior as a clean build. A failed or superseded build must leave the last working game available.

### 12.4 — Verify the gains end to end

Publish before-and-after timings, peak memory, binary sizes and coverage for both profiles. Measure save-to-first-tick latency during Play and check optimized export builds separately.

**Pass when** the [regression suite](../README.md#run-the-tests) passes, including RBS, signal cleanup, resource ownership, reload, automatic reload and macOS export. Preserve scene replacement semantics. Live instance migration remains deferred.

# Milestone 11 — Simplification and developer experience

**11.1–11.6 complete.** The [daily commands](../README.md#first-build-on-apple-silicon-or-linux-x86-64) and the Godot plugin use the same [build driver](../build.py). The original audit and plan are in commit `36aff58`.

## Consolidation results

| Area | Before | After |
| --- | --- | --- |
| Commands | No mise tasks, manual regression sequence | Eight tasks, one regression command |
| Public binding profiles | demo, ui, probe, expanded | demo and expanded. The five-class probe runs in a temporary test project |
| Compiled scripts | 15 development, 8 release | The same 7 in both builds |
| Ruby under demo, including helpers | 613 lines | 192 lines. All 421 lines of test code moved to [fixtures](../tests/fixtures) |
| Test exclusions | Separate generator and export preset lists | Neither needs test filenames |
| Benchmark setup | Both drivers imported a test program | [Shared disposable projects](../tools/project.py) with private godot-cpp headers |
| Unit tests | 22 | 25, adding cleanup, invalid arguments and fixture isolation |

Removed the shell driver, direct generator and native CLIs, duplicate package import paths and the export-only script filter. The new runner, task definitions and tests increased total repository lines. The reduction is in everyday commands, public options and compiled inputs. The native module ABI and reload protocol are unchanged.

## Verification on Apple Silicon

- Built from a fresh copy of tracked sources with `mise install`, the pinned godot-cpp download and the sibling Spinel source tree. Tested a warm build, clean, rebuild, headless Play and editor startup, and a signed release export. Development and release script tables matched byte for byte.
- `mise run test --display` passed the Inspector and RBS checks, both optional binding batches and removal, 42 module swaps, 20 automatic reloads, signal cleanup, resource ownership, 500 streamed sections, native mouse mode and gameplay at 30, 60 and 120 FPS. Editor and CLI exports passed failure recovery and relocated standalone execution.
- Both profile checks passed clean and unchanged builds and gameplay edits. Coverage remained at 18 and 93 classes. A one-run benchmark smoke test completed for Ruby, GDScript and C# after removing unrelated scenes from benchmark projects. Use repeated runs for performance conclusions.
- Linux x86-64 remains unverified in this pass. Export and runtime benchmarks still require Apple Silicon and the macOS template.

## Original implementation plan

### 11.1 — Audit and baseline

At `9f895bc`, mise pins tools but defines no tasks. The README combines a manual build, seven Python check programs, individual Godot invocations and an FPS loop. All 22 generator unit tests pass. Of 15 attached or SceneTree scripts in a development build, eight are fixtures (421 of 613 Ruby lines including helpers). Two hand-maintained exclusion lists still allow SignalProbe into the eight-script export.

**Pass when** each subsystem below has a keep, move or remove decision and the final report compares commands, generated inputs and test results against this baseline.

### 11.2 — Separate the demo and test projects

Move checks, probe scripts, scenes and their UIDs together under tests. Install them in temporary projects only when needed. Delete both the Python and preset lists of test filenames. Extract disposable project setup from check_iteration and Godot assertions from check_exports. Share project setup with both benchmark drivers. Keep the Ruby, GDScript and C# comparison workloads and isolate mutable godot-cpp headers during profile switches.

**Pass when** development and export select the same seven demo scripts, helpers still invalidate builds, and compiled probes, signal cleanup, resource lifetime and scene checks run outside the working demo.

### 11.3 — Consolidate the build

Replace shell argument handling and separate generator entry points with one Python driver for dependency setup, locking, selection, generation and native builds. Keep platform-specific linking, debug/release archives, mode caches and staged publication. Reduce public profiles from four to demo and expanded. Keep the intermediate binding batches in test fixtures. Clean only owned outputs, preserving downloaded dependencies, benchmark data and local SDKs.

**Pass when** invalid options fail early, an unchanged build reuses artifacts, a profile switch and removal regenerate matching outputs, and failed or superseded builds preserve working gameplay.

### 11.4 — Make daily operations discoverable

Define build, play, editor, test, benchmark, coverage, export and clean in mise. Build before launch. Keep editor callbacks on the same driver. Replace the manual test recipe with a fail-fast runner covering generator tests, RBS, both family checks, Inspector, reload, streaming, movement and platformer at 30/60/120 FPS. Identify display and macOS requirements explicitly.

**Pass when** each operation has one documented command, tests report skipped platform checks, and a failed check returns a failing status.

### 11.5 — Review generation and runtime boundaries

Use package imports consistently. Resolve bindings once per build for Ruby, C++, RBS and native dependencies. Keep candidate discovery, signature rendering and coverage separate where their rules differ. Preserve the GameAPI boundary in scripts.h, the language bridge in ruby.cpp, Ruby dispatch in game.rb and the exception and GC shims. Retain plugin debounce, digest checks and the export failure guard. These protect running scenes and previously exported apps.

**Pass when** generated signatures agree, unchanged bindings survive gameplay edits, and real reload, failure recovery and standalone export checks pass without an ABI change.

### 11.6 — Verify and document

Lead the README with setup and daily commands. Move build internals to architecture notes, keep measured history in the roadmap and benchmark report, and retire outdated examples. Exercise a clean checkout, warm rebuild, coverage, regression suite and supported packaging. Record removals, remaining prerequisites and any unverified platforms.

**Pass when** a contributor can build and test from the documented instructions without project-specific environment overrides or manual fixture setup.

# Milestone 10 — Automate Godot API expansion

**10.1 complete.** The candidate report preserves the baseline and ranks compatible declarations by receiver family.

**10.2 complete.** The demo selection builds the original 18 targets. An unchanged repeat skipped formatting, Spinel, native compilation and linking.

**10.3 complete.** The UI batch added 33 methods, 15 properties and one signal. Polygon2D and RayCast2D added 45 methods and 17 properties. The five classes passed compiled gameplay and independent native checks across two scene instances. Exclusions include Range's private callback and float signal, Polygon2D paths and arrays, and ray APIs using Object, CollisionObject2D and RID.

**10.4 complete.** Both the five-class probe and expanded build passed Ruby/RBS agreement, native state checks, signal disconnection, family removal and unchanged rebuilds. The demo regression suite passed, including automatic reload, macOS export, the native mouse check and gameplay at 30, 60 and 120 FPS. Both profiles passed 42 module swaps with GC and resource lifetime checks. The expanded profile also passed editor and CLI macOS exports, failure recovery and standalone launch after relocation. Reversing class and member order in the full API produced identical coverage reports for demo, probe and expanded builds.

## Expanded build results

The optional `expanded` profile adds **75 classes, 941 methods, 337 properties and 24 signals**. Each row is cumulative. Descendants with no declarations can still expose inherited bindings through typed lookup.

| Batch | Classes | Methods | Properties | Signals |
| --- | ---: | ---: | ---: | ---: |
| Demo | 18 | 702 | 198 | 30 |
| Meters | 21 | 735 | 213 | 31 |
| Geometry | 23 | 780 | 230 | 31 |
| Widgets | 67 | 1,275 | 413 | 50 |
| World | 87 | 1,545 | 530 | 54 |
| Services | 93 | 1,643 | 535 | 54 |

The expanded build compiles Range, Container, BaseButton, Separator, PhysicsBody2D, Light2D and VisibleOnScreenNotifier2D families plus selected individual classes. Services include Time, Performance, Geometry2D, InputMap, TranslationServer and AudioServer. [Compiled probes](../tests/check_families.py) exercise representative classes, including GridContainer, Line2D, InputMap and Time. They do not exercise every emitted method.

Expanded lookup names reserve four additional otherwise compatible methods and indirectly exclude two properties across the full API. This leaves 11,108 eligible methods and 3,278 eligible properties. Singleton signals lack an attachment owner. The report lists per-member exclusions and receiver limitations. Classes outside the selection still need compilation and lifetime checks.

### Build cost

See the [Milestone 12 report](../benchmarks/compilation.md) for current results. One Apple M1 Pro run with Godot 4.8 and Spinel 2026.12.22.1 produced the following results. Clean editor builds use fresh godot-cpp objects, bindings and game objects with local sources, the dumped API and the Spinel runtime archive already available. The edit changes the speed default from 360 to 380. Sizes are bytes. Peak RSS covers the entire headless Godot platformer check at 60 FPS, measured with macOS `time -l`. Small differences can reflect run-to-run noise.

| Measurement | Demo | Expanded |
| --- | ---: | ---: |
| Clean editor build | 10.466 s | 18.165 s |
| Unchanged | 0.128 s | 0.147 s |
| Gameplay edit | 1.281 s | 2.238 s |
| Spinel during edit | 0.765 s | 1.721 s |
| libspinel.dylib | 1,561,168 | 2,410,560 |
| libgame.dylib | 1,223,072 | 1,303,264 |
| Peak RSS | 144,080,896 | 144,211,968 |

At Milestone 10, the extra second per edit was the main reason for keeping demo as the default. Both profiles preserve the integer getter import subset and the original resource ownership rules.

## Starting point

Run `mise run coverage` and inspect `build/coverage.txt`. The Godot 4.8 baseline after Milestone 9 is below. The last column measures the gap between compatible signatures and enabled bindings. Compilation, receiver access and lifetime tests can narrow that gap.

| API | Declared | Eligible | Enabled | Eligible but disabled |
| --- | ---: | ---: | ---: | ---: |
| Classes | 1,069 | 782 | 18 | 764 |
| Methods | 17,205 | 11,112 | 702 | 10,410 |
| Properties | 4,270 | 3,280 | 198 | 3,082 |
| Signals | 518 | 251 | 30 | 221 |

## Original implementation order and acceptance checks

### 10.1 — Generate a candidate report

Extend [coverage discovery](../src/api_coverage.py) to classify each candidate by inheritance, runtime availability and how Ruby obtains the receiver. Distinguish scene nodes, singletons, borrowed objects and retained resources. List required ancestors, enum owners, native headers, name conflicts and reasons for deferral. Rank families by additional usable members, counting inherited declarations once.

**Pass when** the report is deterministic under reordered API input, preserves the baseline enabled totals and explains why each candidate is included or deferred. Add synthetic tests for missing dependencies, inherited-only classes, reserved names and unavailable receivers. Leave the default build unchanged in this step.

### 10.2 — Drive generation and native compilation from one selection

Replace the duplicated class lists in [the generator](../src/bindings.py) and native profile with [one resolved selection](../src/selection.py). Preserve the bridge’s required native classes. Generate the build profile before godot-cpp runs, including ancestors and enum dependencies. Feed the same selection into coverage, Ruby, C++, RBS and typed lookup. Keep script attachment eligibility separate from lookup eligibility.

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

Node and Control use checked borrowed IDs. KinematicCollision2D and Texture2D use attachment-owned references with optional early release. [ResourceProbe](../tests/fixtures/resource_probe.rb) checks nulls, wrong types, GC, collision data and texture assignment. The reload test verifies release with a weak reference during repeated module replacements. Other object types remain excluded pending lifetime tests.

## Verification

See [Run the tests](../README.md#run-the-tests) for generator checks, unchanged builds, headless gameplay, the native mouse test, reload and macOS export.

## Performance follow-ups

See the [benchmark report](../benchmarks/README.md) for the baseline. Measure vector boxing and allocation separately from native calls, investigate reusable results while preserving independent return values, and profile signal fan-out and rendered frame pacing.
