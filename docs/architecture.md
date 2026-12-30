# How Godot runs compiled Ruby

See the [README](../README.md) for setup, gameplay examples and tests. Paths below are relative to the repository root.

## Generation and build

The root [build script](../build.rb) shows the order of operations for each mode. [Build helpers](../lib/build/) handle the command line, caches, dependencies, native bridge and packaging. The [SDK driver](../src/sdk.rb) ships as the installed add-on’s own `build.rb`. Its dependencies are listed in [the SDK staging code](../lib/build/sdk.rb).

The [bridge](../lib/build/bridge.rb) pairs each object file with its compiler definitions. The cache checks file timestamps, so macOS packages and releases need separate objects from development builds. The iOS exporter uses the release variant with its own compiler and links the resulting object into its static archive.

The repository driver prepares the bridge, bindings and SDK under a maintainer lock. Windows and Linux use the same SDK driver for the demo and installed projects. It locks the project's `.godot/spinel/` cache and uses relative paths from there. On macOS the source build uses `build/` as its cache. The editor and watch modes use `-O0` for generated C and reuse a precompiled header on macOS. Both optimized gameplay and standalone release use `-O2`. Each optimization level has a cached game object. Release uses its own bridge and archive. Use `mise run build --timing` for native phase timings.

## Test isolation

[The runner](../tests/run.rb) loads Minitest cases from `tests/unit/` and starts integration suites in separate Ruby processes. Each optional binding profile has its own process. [Test helpers](../lib/tests/) manage temporary projects and check the results of Godot scripts. Each scene check has a named test and runs in a fresh Godot process. The suite builds and imports its project once.

[Unit fixtures](../tests/support/) construct small Godot API records in Ruby. Keep these helpers outside `tests/fixtures/`, which is copied into the compiled demo. The [offline package project](../lib/tests/package_project.rb) installs the [sample game](../tests/package/game/) separately to exercise Unicode filenames and nested helpers.

The reload test and profiling benchmark share [editor startup and shutdown](../lib/editor_session.rb). Each reads its own observer output and applies its own checks.

[`lib/project.rb`](../lib/project.rb) stages the build script and its dependencies outside the disposable demo for tests and benchmarks. It shares the installed runtime and API dump and copies godot-cpp so regenerated headers stay local. Checks can overlay `tests/fixtures` on a copy. Normal gameplay and release builds discover the same scripts, with no test names in the generator or preset. The export check first verifies an ordinary app and then instruments a temporary copy to exercise the relocated game.

## Gameplay module replacement

Godot loads `libspinel`, the permanent language and bindings bridge. It loads `libgame` at runtime for the compiled Ruby code, script table and private Spinel kernel. The editor reads Ruby declarations without loading gameplay. Packaged bridges live in `addons/godot_spinel/bin/<platform>/` and load gameplay from `.godot/spinel/`. The Apple Silicon development build retains sibling dylibs in `demo/addons/godot_spinel/`. The bridge checks GameAPI v3, the binding fingerprint and the address of `gs_current_id` before initializing gameplay. Run `mise run build` and restart the editor once when upgrading the bridge.

The replacement test in `mise run test` builds two versions in a temporary project and runs one Godot process. The test alternates the player’s horizontal velocity between 360 and 800 pixels per second over 42 swaps, reusing the same PackedScene. It also checks an incompatible module, signal connections, pickups and forced GC.

Windows replaces locked gameplay DLLs between runs and disables the watcher. On Unix the experimental `RubyLanguage.reload_gameplay()` method is for the main thread between scenes. Free every Ruby attachment first and wait for queued deletions. A live attachment returns `ERR_BUSY`. The bridge validates the new module and initializes it before retiring the previous one. A rejected module leaves the previous code available. Instantiate the scene again after a successful swap. Ruby state is recreated. This test uses single-threaded gameplay with no background tasks or custom signal handlers.

## Binding generation

`build.rb` dumps the Godot API to `build/extension_api.json` on first build and when `mise.toml` changes. Delete the JSON to force a refresh. The build generates `build/profile.json` before invoking godot-cpp.

| Source | Responsibility | Generated files |
| --- | --- | --- |
| `src/selection.rb`, `src/candidates.rb` | Resolve receiver families, lookup names and native dependencies | `profile.json` |
| `src/bindings.rb` | Walk inheritance, validate signatures and emit Ruby, Spinel FFI and typed C++ wrappers | `bindings.rb`, `bindings.inc`, `bindings-skipped.txt`, `wrappers.json` |
| `src/binding_rbs.rb` | Render the public signatures and the compiler subset | `bindings.rbs`, `spinel.rbs` |
| `src/api_coverage.rb` | Apply discovery rules across the entire API with `mise run coverage` | `coverage.txt` |
| `lib/build/bindings.rb` | Prepare bridge metadata and publish the index after all outputs are ready | `binding-names.json`, `fingerprint.h`, `export_rules.inc` |
| `src/generate.rb` | Select compiler wrappers and generate lifecycle dispatch | `compiled.rb`, `entry.rb`, `scripts.inc` |
| `src/exports.rb` | Infer Inspector types from literal defaults and supply accessor metadata to the generator | Included in `entry.rb` and `scripts.inc` |

`SPINEL_PROFILE` selects a named set of families in `src/selection.rb`. The resolver expands descendant selectors in sorted order and includes intermediate node classes so inherited methods are callable. The 18 demo targets retain their original nine typed helpers. Added scene classes get path lookups on Node and SceneTree. Singleton receivers get class methods. `BASES` remains the lifecycle allowlist.

The generator reserves the selected helper names in discovery and Inspector validation. For example, expanded builds reserve `get_line_edit(path)` even on SpinBox. Native dependencies include the permanent bridge, class ancestors and owners of enums used by emitted signatures. The profile includes native-only dependencies without exposing their methods in Ruby. Coverage uses the same resolution without running the formatters or compiler.

The binding cache records the selected profile. The build compares generated JSON with the profile used by each debug or release archive and the currently generated godot-cpp headers. Switching profiles invalidates the affected outputs. The watch path rejects bridge changes. Restart the editor when changing selections.

Discovery and emission share the conversions in `TYPES`. Properties reuse validated accessor methods. Generated calls resolve a non-owning instance ID and check its native type. Vector2 arguments cross as two numbers. Ruby copies returned values immediately from a reusable buffer.

Enums and flags retain their declared names through discovery. The native wrappers convert signed 64-bit values to the exact C++ enum or `BitField<T>`. A property declared as int may use a named getter when its setter agrees. Inherited getters must be enabled and visible. Rect2 and Transform2D cross as four and six scalar components respectively. Their Ruby constructors copy each Vector2.

[`tests/integration/test_rbs.rb`](../tests/integration/test_rbs.rb) validates the RBS and compares generated methods, inheritance, argument counts and defaults. Spinel 2026.12.22.1 rejects contradictory return types under `--strict-rbs`, including a typed lookup when the result class exists. It ignores the seed if that class is absent. Production builds pass only parameterless integer instance methods to `--rbs`. The full file also describes enums, nullable results, singleton methods, signals, setters and optional arguments.

Rufo and clang-format run when the API, generator, formatter pins or style files change. Only changed outputs are rewritten. The script digest includes helpers, renames and deletions outside addons and hidden directories. Plain helpers stay out of the attachment registry.

Spinel 2026.12.22.1 rejects `--incremental` with `--ext-init`. To reduce the work on each save, the generator records wrapper bodies, FFI declarations and property dependencies in `wrappers.json` before formatting. The public `bindings.rb`, both RBS files and the native bridge still cover the selected profile.

The entry point imports `compiled.rb`. This file keeps class declarations, value types, enums and identity helpers. It includes every matching receiver for names in gameplay, helpers, dispatch and `src/game.rb`. A property pulls in its getter and setter, including inherited accessors. Looking for identifiers in strings and comments can keep extra wrappers. Dynamic lookup markers such as `public_send` and `respond_to?` in project sources retain all wrappers. Keep helpers in the scanned project tree and use literal `require_relative` paths. This selection does not add reflection support to Spinel.

An unchanged build checks script paths and contents before parsing. `scripts.sha256` marks successful generation for the current binding metadata. The separate `ruby-sources.sha256` changes only with project sources, so reformatting identical bindings leaves the compiler cache valid.

The build caches bindings, native objects and a macOS precompiled header. Independent native work overlaps Ruby compilation. The maintainer build links the bridge first. The SDK stages gameplay and checks the script revision before publishing. Unix uses an atomic rename. Windows moves the previous DLL aside, restores it on failure and retries cleanup on subsequent builds.

## Script instances and signals

`src/ruby.cpp` registers the language, loads scripts and dispatches callbacks. Editor placeholders read Inspector declarations from source. Keep their declaration pattern and inherited name exclusions in sync with `src/exports.rb`. Runtime instances use compiled accessors. Scene files store overrides.

`src/game.rb` and `src/ruby.cpp` provide handwritten Node, Label and SceneTree helpers. Ruby registries retain one script instance per attachment. `Godot.resolve_node_2d` reuses that instance for spawned scenes and signal arguments. Generated lookups on Node and SceneTree call `gs_child_id` with the receiver ID, its relative path, the child path and the expected native class. A zero ID maps to `nil`. Ruby returns a compatible registered instance or binds a fresh wrapper to the ID. Rebinding it would reset its connections. Relative lookups use the receiver’s native ID even when another script makes the call.

Each attached script holds its signal blocks in GC-traced Ruby objects. Godot binds a slot number to a method on the owner. The bridge dispatches event 5 with that slot and an optional Node2D instance ID. Each connection records the source ID separately. A child’s `tree_exiting` disconnects its callables and dispatches event 6 to clear the corresponding Ruby slots for reuse. Detach disconnects surviving sources and removes the script from both registries.

Node and Control arguments are resolved through ObjectDB. Ruby checks non-null arguments before passing IDs, and generated C++ casts again before use. Texture2D and KinematicCollision2D returns acquire one native `Ref<RefCounted>` per ID in the active attachment. `release` drops that hold early. Otherwise the attachment destructor releases it, even if the Ruby wrapper was collected earlier. Passing a wrapper to another script does not transfer ownership. The reload test runs a texture weak-reference check and a physics collision before each scene replacement.

## Reload during Play

On Unix, the editor plugin in `demo/addons/godot_spinel/plugin.gd` polls Ruby content hashes every 40 ms and debounces saves for 75 ms. One worker invokes the driver in watch mode. The editor rechecks sources before accepting results and coalesces pending saves. Stop discards outstanding results. A new Play or plugin shutdown joins the worker.

Editor and CLI builds share a lock. `src/build_native.rb` compares paths and change times across generation and compilation. Concurrent edits invalidate Spinel’s cache and return status 75 for a retry. Watch builds link a fresh file and return the installed module’s SHA-256.

The editor sends `spinel:reload` through the debugger. `RubyLanguage::_frame` pins the library with a temporary hard link and verifies the digest before unloading the scene. It keeps the PackedScene and requests scene recreation with the accepted module. Compilation failures leave the scene running. A rejected load recreates the scene with the previous module.

## Module lifetime

- The GDExtension loads `libspinel`. Its exported `gs_*` bindings serve the private Spinel kernel in `libgame`. The only public gameplay entry is `spinel_game` in `src/module.cpp`. Bump `GAME_ABI` in `src/scripts.h` for incompatible binding or dispatch changes.
- `RubyLanguage.reload_gameplay()` opens a fresh copy of the installed module on the main thread between scenes. The bridge checks ABI and host identity, initializes the candidate and advances the generation for cached script metadata. All Ruby attachments must be gone. A Ruby SceneTree script itself counts as an attachment.
- The pinned runtime lacks a shutdown API. `src/module_gc.c` builds the collector from the matching source so it can release the private mark stack and mapped slab after a final collection. The host restores fault handlers and `src/runtime.c` restores the thread’s alternate stack. Recheck these internals when updating Spinel. Background workers, profiling hooks, user finalizers and arbitrary external resources have not been validated for unload.

The bridge owns cached callback names from scene initialization through shutdown. Keep them outside `libgame` so they survive replacement. The cached SceneTree pointer is borrowed from the attachment owner. `src/runtime.c` catches Spinel exceptions.

## macOS export

The repository-only export plugin in `development.gd` runs `ruby build.rb release` synchronously. Release builds omit debugger capture and module replacement. Export all resources so dynamically loaded PackedScenes remain available.

In Godot 4.8, the export callback returns void. Reporting an error alone leaves the export running. On build failure the plugin temporarily selects an impossible template path under `project.godot` and restores the original option in `_export_end`. The exporter tries to open the template before clearing the destination. Recheck this ordering when upgrading Godot and run `mise run test`.

## References

- [Spinel host library documentation](https://github.com/matz/spinel/blob/master/docs/spin.md) and the matching local release's `docs/spin.md` and `test/ext/`
- [Godot GDExtension overview](https://docs.godotengine.org/en/stable/engine_details/engine_api/gdextension/what_is_gdextension.html)
- [ScriptLanguageExtension](https://docs.godotengine.org/en/stable/classes/class_scriptlanguageextension.html) and [ScriptExtension](https://docs.godotengine.org/en/stable/classes/class_scriptextension.html)
- [EditorPlugin](https://docs.godotengine.org/en/stable/classes/class_editorplugin.html) and [EditorExportPlugin](https://docs.godotengine.org/en/stable/classes/class_editorexportplugin.html)
