# Godot games in Ruby

I want to build Godot 4 games with `.rb` scripts. The experience I'm after is similar to C# in Godot. I want to attach a Ruby file to a node, edit it, press Play, and see the game run. Performance matters enough that I'm happy to compile Ruby to C and then to native code before Play and during export. I don't want to write C glue for each gameplay script.

## Completed milestone 8.5 — Gameplay performance

Read [the benchmark report](benchmarks/README.md) for inputs, tool versions, timing tables, GC totals and limitations. Run `python3 -B benchmarks/run.py --languages rb84 rb gd cs --name final --profile --soak` after building. The optional Godot 4.8 .NET editor and macOS template are installed locally under ignored `build/net`. The editor selected an old system SDK for publishing, so the benchmark runner used the mise .NET 10 SDK to supply the ExportRelease payload. No change to the development Godot installation was required.

- `benchmarks/` uses disposable projects and independent headless arm64 release processes. The original Ruby gameplay and typed GDScript and C# ports matched across 18,000 physics ticks. Each run checked 100 section transitions or starts, 100 jumps, 72 respawns, 100 points and the same trajectory hash. All three current implementations had a median 76 µs physics interval. Measure rendered frame pacing separately before extrapolating to a game.
- The original bridge spent substantial callback time constructing temporary StringNames. `src/ruby.cpp` now owns six names from scene initialization until shutdown, independent of gameplay generations. It checks the SceneTree cast once per attachment. Preserve the borrowed pointer's owner lifetime and keep the names out of libgame. No change to GAME_ABI, exception handling, registry roots, signal tokens or collector teardown.
- Across five processes, 2,000 callbacks fell from 847 to 133 µs, 20,000 signal deliveries from 11.99 to 3.56 ms and 1,000 scene lifetimes with connections from 7.28 to 5.29 ms. A receiver-type cache did not help position traffic and was removed. Binding calls still resolve IDs and validate native types.
- Next, isolate the cost of vector boxing and allocation versus native calls. Investigate value specialization or explicit reusable result APIs while preserving independent return values. Then profile realistic signal fan-out and rendered gameplay. Live instance migration (8.3.3) remains deferred.

### Verification on the M1 Pro

The complete README suite passed, including 11 unit tests, Inspector overrides, iteration, 42 guarded module swaps, 20 automatic replacements, editor and CLI macOS exports, identity and GC checks, 500 streamed sections and both frame-rate tests at 30, 60 and 120 Hz. Warm unchanged, gameplay, helper and export-property builds took 70, 605, 607 and 590 ms. Automatic saves reached the first new physics tick in 871 ms median versus 865 ms in 8.4. Maximum ordinary latency was 951 ms and the longest physics gap was 42 ms.

The separate 360,000-tick Ruby run peaked at 112 MiB sampled RSS with 553 collections, including 70 full, and 9.2 ms cumulative collector time. The disposable build reads existing counters before shutdown. The test resets the world every 100 sections, so long-lived pickup history and multi-hour real-time memory behavior still need separate testing.

<details>
<summary>Original milestone 8.5 brief</summary>

Complete this as **one continuous pass** from the 8.4 baseline (`16fe44e`) through measured improvements and regression verification. Keep everything together for one eventual commit. Do not pause for approval between steps or commit until asked. Live instance migration (8.3.3) stays deferred.

The question is where compiled Ruby saves time, where integration overhead dominates and what matters in an actual game. Compare optimized Ruby with idiomatic typed GDScript on Apple Silicon using Godot 4.8 standalone release exports. Include C# where practical with a matching Godot .NET editor and release template. Record any differences in runtime or workload and explain any missing comparisons. A local .NET SDK alone does not establish that Godot .NET is available.

### Workloads and measurement

- Cover numeric simulation, Vector2 arithmetic and allocation, node position reads and writes, many scripted nodes receiving per-frame callbacks, scene instantiation and teardown, signal delivery, allocation pressure and GC. Include a deterministic scrolling platformer run with movement, jumps, pickups, streamed sections and respawns.
- Keep comparison code and profiling tools out of the shipped demo. Use disposable projects, equivalent work, identical inputs, seeds, simulation steps and engine settings. Verify results with checksums or observable game state before comparing timings. Keep the existing Ruby platformer and visuals intact.
- Provide one documented command to build and run the suite. Record versions, hardware, build flags, workload sizes and sampling settings. Separate startup and warm-up from steady-state measurements. Use elapsed wall time for fixed amounts of work, repeat across processes and report medians, variation and frame-time tails where meaningful. Distinguish headless throughput from rendered gameplay. Track memory over a sustained run and distinguish observed stalls from GC pauses confirmed by instrumentation.
- Save machine-readable results under ignored build output. Include a concise reproducible comparison in the documentation, with units, absolute results, ratios and limitations. Avoid hard pass/fail thresholds on noisy timings.

### Completion criteria

1. Capture the baseline before changing runtime performance. Profile representative workloads and identify the main costs with evidence. Investigate dispatch, object lookup, binding calls, value conversions, allocations and collection as the data warrants.
2. Implement targeted improvements, rerun the same suite and report before/after results and tradeoffs. Keep changes with repeatable benefits. If a proposed optimization fails to help, revert that experiment and record the finding. Keep instrumentation out of timed release builds unless its overhead is quantified.
3. Preserve the bridge/game module boundary, GC roots, signal lifetime, custom Spinel cleanup, Inspector behavior, F5, automatic reload and standalone exports. Review `src/module_gc.c` and `src/runtime.c` before touching runtime behavior. Leave the sibling Spinel checkout unchanged.
4. Run the full README regression suite, including `check_iteration.py`, `check_reload.py`, `check_auto_reload.py` and `check_macos_export.py`. Compare iteration and reload behavior with 8.4. Update README.md and PROJECT_CONTEXT.md with commands, verified results, remaining bottlenecks and recommended follow-up.

</details>

## Completed milestone 8.4 — Standalone macOS exports

The included macOS arm64 preset works from Project → Export and `--export-release macOS`. See README.md for setup and commands. The development Mac now has the official 4.8 stable macOS template installed from the SHA-256-verified standard template archive. Other export platforms remain future work.

- The editor plugin registers an EditorExportPlugin. Its synchronous export callback runs `build.sh --export` with the same build lock and source revision checks as Play. The build shares generated inputs and tracks changes when switching modes. It omits the demo's Ruby test entry points, uses optimized game C and a separate `template_release` godot-cpp bridge. Both export libraries live under the ignored addon `.export/` directory, leaving the development pair intact. The release bridge excludes debugger capture and manual and automatic module replacement.
- In Godot 4.8 the [export callback](https://docs.godotengine.org/en/latest/classes/class_editorexportplugin.html) returns void. Reporting an error alone does not abort. The macOS exporter opens the selected template immediately after export notification and before clearing the destination. On build failure the plugin temporarily selects an impossible template path under the project.godot file, then restores the original option in `_export_end`. This produces a secondary template error and a failing CLI exit. Recheck this ordering on engine upgrades. This protects against compilation failures only.
- The extension descriptor selects the bridge by editor/template feature and declares libgame as a template dependency. Godot copies and ad-hoc signs both dylibs in Contents/Frameworks. The standalone bridge opens its sibling via `@loader_path/libgame.dylib`. The game links back to `@loader_path/libspinel.dylib`. Keep the shared ABI check, signal restoration, alternate stack cleanup and private collector destructor intact.
- Export all resources to retain dynamically loaded PackedScenes. The export plugin substitutes a short marker for each Ruby file at its original path. RubyLoader still reads from the PCK. The compiled script table supplies runtime declarations, so the original source is unnecessary. Scene overrides stay in Godot resources. The preset excludes editor scripts and the demo checks. Keep its test exclusions aligned with src/generate.py.

### Verification on Apple Silicon

`python3 -B tests/check_macos_export.py` drives the English Godot 4.8 Project menu and export dialog headlessly in a disposable copy, then exports via the release CLI. The release test adds an observer only to that copy, verifies an immediate coin edit and a serialized value of 7 yield 21 points, and checks physics, section streaming, signals, respawn and cleanup. It verifies signatures, arm64 dependencies, source replacement, failure without changing any app file, recovery and launch with the project moved aside and no tools on PATH.

On this M1 Pro the unchanged platformer exported from an editor build in 6.20 s with both godot-cpp archives cached, including 2.35 s of native build time. Repeat export took 3.22 s including an 81 ms build check. Release size was 68.56 MiB. Launch Services and direct windowed launches worked after moving the app and deleting the disposable project. Two warm launches loaded the first hazard script in 0.66–0.68 s. The native libraries report macOS 27.0 as their deployment target on this host. Older systems and distribution signing are unverified.

A separate editor run confirmed that a syntax error produced a clickable Ruby location, created no app and allowed successful export after correction in the same session. All existing tests passed, including 11 unit tests, Inspector serialization, iteration, 42 swaps, GC, streaming, motion and platformer tests. The automatic Play test completed 20 replacements at 865 ms median, 969 ms maximum and a 45 ms longest physics gap.

## Completed milestone 8.3.2

Milestone 8.3.2 automatically rebuilds saved Ruby changes during editor Play and restarts the current scene in the same game process. The permanent bridge, replaceable gameplay module, live Inspector updates and pre-Play build remain in place. Use mise-managed Godot 4.8 stable, the pinned official godot-cpp revision in `build.sh`, and Spinel 2026.12.22.1. On this Apple Silicon Mac, the matching source is already in `../spinel` at revision `955e161b`. See README.md for build instructions and source overrides.

- F5 runs `demo/platformer.tscn`. Arrow keys move and Space jumps. The CharacterBody2D script in `demo/platform_player.rb` uses generated Input methods, velocity, floor contacts and move_and_slide in `_physics_process(delta)`.
- `demo/platformer.rb` streams five 1,280-pixel sections around the player (fewer at the left edge). By default each holds solid ground, four one-way platforms, up to four coins and one hazard. Pickup history survives section eviction. Hazards schedule a respawn on the next physics tick.
- `demo/main.tscn` has a plain Control with `main.rb` attached. It displays a frame counter and elapsed seconds. Every attachment owns a Ruby object held in a GC-traced registry until detach or destruction.
- Open `demo/player.tscn` and press F6. A regular Node2D moves right at 120 pixels per second. Its `player.rb` reuses a Vector2 and calls `translate` with a distance computed by `lib/movement.rb` via `require_relative`.
- The Ruby editor language supports creating and loading scripts. Node2D attachment, saving and reopening were verified headlessly. The GDScript editor plugin builds before Play and watches saved scripts and helpers during Play. Five tests run as Ruby SceneTree scripts. A GDScript test independently drives and observes the platformer.

## How the code fits together

- `build.sh` obtains `build/extension_api.json` from Godot, builds the godot-cpp subset in `src/profile.json`, compiles Ruby to C and links a GDExtension. Generated files stay under ignored `build/`. The plugin selects `--editor` for unoptimized game code. Pass `--timing` for per-stage timings. Spinel 2026.12.22.1 rejects `--incremental` with `--ext-init`. The build caches binding discovery, native objects and a macOS precompiled header. Independent native work overlaps Spinel compilation. Both links finish before publication. Each library is replaced atomically. Gameplay edits only relink libgame.
- `src/bindings.py` walks class inheritance and generates Ruby wrappers, Spinel FFI declarations and typed C++ calls in `build/bindings.rb` and `build/bindings.inc`. The binding targets (`TARGETS`) are independent of the script bases (`BASES`). Discovery and emission share the conversions in `TYPES`. Vector2 values cross as two numbers. Native calls resolve Godot instance IDs and check their type.
- `src/generate.py` discovers Control, Node2D, CharacterBody2D, Area2D and SceneTree scripts, hashes Ruby sources including helpers, and generates lifecycle dispatch. Plain helpers stay out of the script registry.
- `src/ruby.cpp` handles editor integration, resource loading, script instances and callbacks. `src/game.rb` and `src/ruby.cpp` still contain handwritten Node, Label and SceneTree helpers. `src/runtime.c` catches Spinel exceptions.
- `src/exports.py` infers types from literal `export :speed, default: 360.0` declarations. The generator emits getters and setters in `build/entry.rb` and declarations in `build/scripts.inc`. The editor updates placeholders from Ruby source using the same declaration pattern and inherited name exclusions. Runtime instances use declarations linked with the compiled accessors. Overrides live in scene files. The plugin refreshes closed scripts attached to the active scene on filesystem changes and focus, and links to the first recognized Ruby diagnostic on build failure.
- `Godot.resolve_node_2d` in `src/game.rb` consults the attachment registry for signal arguments, typed lookups and spawned scenes. It creates a plain Node2D wrapper only for nodes without a registered Ruby instance. Relative lookups use the receiver’s native ID, including when invoked by a different script. The generic Node helper retains its path-based API.
- Signal accessors are generated from Godot metadata. Each script stores blocks in GC-traced Ruby objects. Godot binds a slot number to a method on the owner. The bridge dispatches event 5 with that slot and an optional Node2D instance ID. Detach disconnects the native callables and removes the script from both registries. Connections currently target signals on the attached owner only.

## Automatic recompilation

- `demo/addons/godot_spinel/plugin.gd` polls Ruby content hashes every 40 ms during Play and debounces saves for 75 ms. Content hashes catch same-second external edits. This scans the small demo on the editor thread and may need a different watcher for large projects. A single Godot Thread runs `build.sh --editor --watch`. The editor rechecks sources before accepting results, coalesces pending saves and reuses the clickable build panel for failures. Stop discards outstanding results. A new Play or plugin shutdown joins an outstanding worker.
- The existing build lock serializes editor and CLI builds. `src/build_native.py` compares paths and nanosecond change times across generation and compilation, invalidates Spinel’s cache on concurrent edits and returns 75 for a watch retry. Watch builds always link a fresh file, refuse a stale native bridge and return the installed module’s SHA-256. On macOS the build process opens the staged library once without calling game_init. This moves most first-load overhead out of the game process.
- The editor sends `spinel:reload` over active debugger sessions. The bridge accepts it only in an editor binary with an active debugger outside the editor UI. The capture queues a digest. `RubyLanguage::_frame` pins the library with a temporary hard link and verifies that digest before tearing down the current scene. It retains the PackedScene, unloads the scene, calls the existing guarded loader and requests scene recreation. A rejected load recreates the scene using the old module. Compilation failures never request teardown. Keep all Ruby attachments under the current scene. Persistent Ruby autoloads or detached instances prevent replacement.
- The game still runs entirely in Ruby. Scene recreation resets gameplay state and recreates signal blocks. Live migration of instances, variables and connections belongs to 8.3.3.

## Module lifetime

- The GDExtension loads `libspinel`. Its exported `gs_*` bindings serve the private Spinel kernel in `libgame`. The only public gameplay entry is `spinel_game` in `src/module.cpp`. Bump `GAME_ABI` in `src/scripts.h` for incompatible binding or dispatch changes.
- `RubyLanguage.reload_gameplay()` opens a fresh copy of the installed module on the main thread between scenes. The bridge checks ABI and host identity, initializes the candidate and advances the generation for cached script metadata. All Ruby attachments must be gone. A Ruby SceneTree script itself counts as an attachment.
- The pinned runtime lacks a shutdown API. `src/module_gc.c` builds the collector from the matching source so it can release the private mark stack and mapped slab after a final collection. The host restores fault handlers and `src/runtime.c` restores the thread’s alternate stack. Recheck these internals when updating Spinel. Background workers, profiling hooks, user finalizers and arbitrary external resources have not been validated for unload.

## Godot 4.8 coverage

Run `./build.sh --coverage` for the complete report in `build/coverage.txt`. Of 1,069 classes, 720 declare at least one compatible member. Signature checks accept 9,089 of 17,205 methods, 2,649 of 4,270 properties and 251 of 518 signals. The enabled build generates 260 methods, 61 properties and 10 signals across CanvasItem, Node2D, CollisionObject2D, PhysicsBody2D, CharacterBody2D, Area2D, Input and Engine. The last two are singletons.

Supported values include bool, int, float, String, StringName, Vector2, Vector2i, Vector3 and Color. Numeric and boolean defaults now enable both Node2D move_local methods and optional input parameters. Static, virtual, variadic, unsupported default expressions, indexed properties and invalid accessors remain excluded. See `build/bindings-skipped.txt` for the enabled classes. General object arguments, enums, arrays, dictionaries and Variant still need conversions.

## Verification on macOS arm64

The native build uses `libgodot-cpp.macos.template_debug.arm64.a`, Apple Clang, GNU make and two dynamic libraries. A clean build and headless import succeeded. The counter test and motion tests at 30 and 120 fixed FPS passed before and after discovery. The Linux x86-64 build path remains in place and was not run on this Mac.

Run `python3 -B tests/check_iteration.py` after building to time unchanged, player, helper and export edits. It exercises Inspector refresh and failed build recovery in one editor, then runs the existing platformer.

Eleven generator tests passed. The Inspector test edited nine properties in a disposable platformer copy and reopened the saved scenes in a second editor process. Using the same library, it verified speed, gravity, jump force, platform count, height and spacing, score prefix, coin value and respawn behavior. `demo/check_exports.rb` exercises Ruby setters and independent coin instances across GC.

The streaming stress test loaded 500 sections and verified 100 pickups after forced GC, backtracking, and cleanup of both Ruby registries. The headless platformer test at 30, 60 and 120 fixed FPS verified gravity, movement, stopping, jumping, rejection of a midair jump, one-way platform landing, score updates, hazard respawn, wall contact and multiple blocks on one signal. The bindings test checks spawn and lookup identity across GC, relative lookup, native fallback, detach and fresh identity after reattachment. It also exercises inherited visibility, integer and color properties, singleton calls and string results. The compiled `check_bindings.rb` rotated the player 90 degrees, translated it globally from (10, 20) to (13, 16), and verified that local (1, 0) mapped to (13, 17). An unchanged rebuild preserved generated files, objects and library timestamps and skipped compilation and linking. In an isolated build, doubling only the movement helper's speed produced x=250 instead of x=130 after one second, triggering the expected motion assertion. See README.md for the test commands.

Run `python3 -B tests/check_auto_reload.py` for the editor Play acceptance test. On macOS arm64 it completed 20 automatic replacements in one headless game PID, checking external and editor saves, movement, jumping, defaults, helpers, a syntax error and recovery, overlapping saves, GC and signal connections. In the final run, ordinary edits took 864 ms median and 928 ms maximum from save to the first new physics tick. The last save in a burst took 918 ms. The old scene advanced 49–54 physics ticks on ordinary edits. The longest gap between physics observations was 38 ms, down from 143 ms before warming the staged library. RSS samples ranged from 142,336 to 142,384 KiB. Timing depends on system load and earlier runs included saves over one second.

The module test ran 42 swaps in one process, alternating 360 and 800 px/s with the same cached platformer scene. A separate headless macOS run sampled resident memory at 143,168 KiB on swap 6 and 143,232 KiB on swap 41. Longer sessions still need profiling.

## References

- [Spinel host library documentation](https://github.com/matz/spinel/blob/master/docs/spin.md) and the matching local release's `docs/spin.md` and `test/ext/`
- [Godot GDExtension overview](https://docs.godotengine.org/en/stable/engine_details/engine_api/gdextension/what_is_gdextension.html)
- [ScriptLanguageExtension](https://docs.godotengine.org/en/stable/classes/class_scriptlanguageextension.html) and [ScriptExtension](https://docs.godotengine.org/en/stable/classes/class_scriptextension.html)
- [EditorPlugin](https://docs.godotengine.org/en/stable/classes/class_editorplugin.html) and [EditorExportPlugin](https://docs.godotengine.org/en/stable/classes/class_editorexportplugin.html)
