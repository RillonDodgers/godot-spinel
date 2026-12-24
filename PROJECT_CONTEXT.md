# Godot games in Ruby

I want to build Godot 4 games with `.rb` scripts. The experience I'm after is similar to C# in Godot. I want to attach a Ruby file to a node, edit it, press Play, and see the game run. Performance matters enough that I'm happy to compile Ruby to C and then to native code before Play and during export. I don't want to write C glue for each gameplay script.

## Current milestone

Milestone 8.3.1 separates the permanent Godot bridge from replaceable gameplay modules. The editor keeps the faster builds and live Inspector updates from 8.1 and 8.2. Use mise-managed Godot 4.8 stable, the pinned official godot-cpp revision in `build.sh`, and Spinel 2026.12.22.1. On this Apple Silicon Mac, the matching source is already in `../spinel` at revision `955e161b`. See README.md for build instructions and source overrides.

- F5 runs `demo/platformer.tscn`. Arrow keys move and Space jumps. The CharacterBody2D script in `demo/platform_player.rb` uses generated Input methods, velocity, floor contacts and move_and_slide in `_physics_process(delta)`.
- `demo/platformer.rb` streams five 1,280-pixel sections around the player (fewer at the left edge). By default each holds solid ground, four one-way platforms, up to four coins and one hazard. Pickup history survives section eviction. Hazards schedule a respawn on the next physics tick.
- `demo/main.tscn` has a plain Control with `main.rb` attached. It displays a frame counter and elapsed seconds. Every attachment owns a Ruby object held in a GC-traced registry until detach or destruction.
- Open `demo/player.tscn` and press F6. A regular Node2D moves right at 120 pixels per second. Its `player.rb` reuses a Vector2 and calls `translate` with a distance computed by `lib/movement.rb` via `require_relative`.
- The Ruby editor language supports creating and loading scripts. Node2D attachment, saving and reopening were verified headlessly. The GDScript editor plugin builds before Play. Five tests run as Ruby SceneTree scripts. A GDScript test independently drives and observes the platformer.

## How the code fits together

- `build.sh` obtains `build/extension_api.json` from Godot, builds the godot-cpp subset in `src/profile.json`, compiles Ruby to C and links a GDExtension. Generated files stay under ignored `build/`. The plugin selects `--editor` for unoptimized game code. Pass `--timing` for per-stage timings. Spinel 2026.12.22.1 rejects `--incremental` with `--ext-init`. The build caches binding discovery, native objects and a macOS precompiled header. Independent native work overlaps Spinel compilation. Both links finish before publication. Each library is replaced atomically. Gameplay edits only relink libgame.
- `src/bindings.py` walks class inheritance and generates Ruby wrappers, Spinel FFI declarations and typed C++ calls in `build/bindings.rb` and `build/bindings.inc`. The binding targets (`TARGETS`) are independent of the script bases (`BASES`). Discovery and emission share the conversions in `TYPES`. Vector2 values cross as two numbers. Native calls resolve Godot instance IDs and check their type.
- `src/generate.py` discovers Control, Node2D, CharacterBody2D, Area2D and SceneTree scripts, hashes Ruby sources including helpers, and generates lifecycle dispatch. Plain helpers stay out of the script registry.
- `src/ruby.cpp` handles editor integration, resource loading, script instances and callbacks. `src/game.rb` and `src/ruby.cpp` still contain handwritten Node, Label and SceneTree helpers. `src/runtime.c` catches Spinel exceptions.
- `src/exports.py` infers types from literal `export :speed, default: 360.0` declarations. The generator emits getters and setters in `build/entry.rb` and declarations in `build/scripts.inc`. The editor updates placeholders from Ruby source using the same declaration pattern and inherited name exclusions. Runtime instances use declarations linked with the compiled accessors. Overrides live in scene files. The plugin refreshes closed scripts attached to the active scene on filesystem changes and focus, and links to the first recognized Ruby diagnostic on build failure.
- `Godot.resolve_node_2d` in `src/game.rb` consults the attachment registry for signal arguments, typed lookups and spawned scenes. It creates a plain Node2D wrapper only for nodes without a registered Ruby instance. Relative lookups use the receiver’s native ID, including when invoked by a different script. The generic Node helper retains its path-based API.
- Signal accessors are generated from Godot metadata. Each script stores blocks in GC-traced Ruby objects. Godot binds a slot number to a method on the owner. The bridge dispatches event 5 with that slot and an optional Node2D instance ID. Detach disconnects the native callables and removes the script from both registries. Connections currently target signals on the attached owner only.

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

The module test ran 42 swaps in one process, alternating 360 and 800 px/s with the same cached platformer scene. A separate headless macOS run sampled resident memory at 143,168 KiB on swap 6 and 143,232 KiB on swap 41. Longer sessions still need profiling.

Automatic rebuilding during play, live state migration, standalone game exports and comparative performance benchmarks remain future work. Performance relative to GDScript or C# remains unmeasured.

## References

- [Spinel host library documentation](https://github.com/matz/spinel/blob/master/docs/spin.md) and the matching local release's `docs/spin.md` and `test/ext/`
- [Godot GDExtension overview](https://docs.godotengine.org/en/stable/engine_details/engine_api/gdextension/what_is_gdextension.html)
- [ScriptLanguageExtension](https://docs.godotengine.org/en/stable/classes/class_scriptlanguageextension.html) and [ScriptExtension](https://docs.godotengine.org/en/stable/classes/class_scriptextension.html)
- [EditorPlugin](https://docs.godotengine.org/en/stable/classes/class_editorplugin.html) and [EditorExportPlugin](https://docs.godotengine.org/en/stable/classes/class_editorexportplugin.html)
