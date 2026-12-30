# How Godot runs compiled Ruby

See the [README](../README.md) for setup, gameplay examples and tests. Paths below are relative to the repository root.

## Generation and build

The root [build script](../build.rb) shows the order of operations for each mode. [Build helpers](../lib/build/) handle the command line, caches, dependencies, native bridge and packaging. The [SDK driver](../src/sdk.rb) ships as the installed add-on’s own `build.rb`. Its dependencies are listed in [the SDK staging code](../lib/build/sdk.rb).

The [bridge](../lib/build/bridge.rb) pairs each object file with its compiler definitions. The cache checks file timestamps, so macOS packages and releases need separate objects from development builds. The iOS exporter uses the release variant with its own compiler and links the resulting object into its static archive.

The repository driver prepares the bridge, bindings and SDK under a maintainer lock. Windows and Linux use the same SDK driver for the demo and installed projects. It locks the project's `.godot/spinel/` cache and uses relative paths from there. On macOS the source build uses `build/` as its cache. The editor and watch modes use `-O0` for generated C and reuse a precompiled header on macOS. Both optimized gameplay and standalone release use `-O2`. Each optimization level has a cached game object. Release uses its own bridge and archive. Use `mise run build --timing` for native phase timings.

## Test isolation

[The runner](../tests/run.rb) loads Minitest cases from `tests/unit/` and starts integration suites in separate Ruby processes. The node matrix uses one build and one Godot process. A separate inventory walks the children of Node in the API dump. It checks the generated metadata and emits explicit Ruby assertions before compilation. The runner compares the expected class names with the results to detect missing or repeated checks. The headless run identifies the XR-only constructor separately.

For a small edit, run `mise run unit` or `mise run focus runtime`. The focused runner keeps a locked fixture cache in `build/test-scenes`. The full run isolates module swaps, cache mutation, export and other destructive checks in temporary projects. [Test helpers](../lib/tests/) manage temporary projects and check the results of Godot scripts. Each scene check has a named test and runs in a fresh Godot process. The suite builds and imports its project once.

[Unit fixtures](../tests/support/) construct small Godot API records in Ruby. Keep these helpers outside `tests/fixtures/`, which is copied into the compiled demo. The [offline package project](../lib/tests/package_project.rb) installs the [sample game](../tests/package/game/) separately to exercise Unicode filenames and nested helpers.

The reload test and profiling benchmark share [editor startup and shutdown](../lib/editor_session.rb). Each reads its own observer output and applies its own checks.

[`lib/project.rb`](../lib/project.rb) stages the build script and its dependencies outside the disposable demo for tests and benchmarks. It shares the installed runtime and API dump and copies godot-cpp so regenerated headers stay local. Checks can overlay `tests/fixtures` on a copy. Normal gameplay and release builds discover the same scripts, with no test names in the generator or preset. The export check first verifies an ordinary app and then instruments a temporary copy to exercise the relocated game.

## Gameplay module replacement

Godot loads `libspinel`, the permanent language and bindings bridge. It loads `libgame` at runtime for the compiled Ruby code, script table and private Spinel kernel. The editor reads Ruby declarations without loading gameplay. Packaged bridges live in `addons/godot_spinel/bin/<platform>/` and load gameplay from `.godot/spinel/`. The Apple Silicon development build retains sibling dylibs in `demo/addons/godot_spinel/`. The bridge checks GameAPI v3, the binding fingerprint and the address of `gs_current_id` before initializing gameplay. Run `mise run build` and restart the editor once when upgrading the bridge.

The replacement test in `mise run test` builds two versions in a temporary project and runs one Godot process. The test alternates the player’s horizontal velocity between 360 and 800 pixels per second over 42 swaps, reusing the same PackedScene. It also checks an incompatible module, signal connections, pickups and forced GC.

Windows replaces locked gameplay DLLs between runs and disables the watcher. On Unix the experimental `RubyLanguage.reload_gameplay()` method is for the main thread between scenes. Free every Ruby attachment first and wait for queued deletions. A live attachment returns `ERR_BUSY`. The bridge validates the new module and initializes it before retiring the previous one. A rejected module leaves the previous code available. Instantiate the scene again after a successful swap. Ruby state is recreated. This test uses single-threaded gameplay with no background tasks or custom signal handlers.

## Binding generation

The first build dumps Godot's API to `build/extension_api.json`. The build refreshes the dump after `mise.toml` changes. Delete the JSON to force a refresh.

| Source | Responsibility |
| --- | --- |
| [selection.rb](../src/selection.rb) | Limit godot-cpp compilation to the bridge's native dependencies |
| [catalog.rb](../src/catalog.rb) | Walk core classes, collect enums, derive the node hierarchy and assign numeric method slots |
| [runtime_bindings.rb](../src/runtime_bindings.rb) | Emit the native table, public RBS, compiler pins, wrapper index and coverage report |
| [runtime_source.rb](../src/runtime_source.rb) | Generate concrete factories, named wrappers, value conversions and script delegates |
| [generate.rb](../src/generate.rb) | Compile the script inventory, attachment dispatch and Inspector accessors |
| [variant_bridge.h](../src/variant_bridge.h) | Resolve versioned Godot MethodBinds and marshal each call |
| [bindings.rb](../lib/build/bindings.rb) | Publish reserved names and matching SDK and native fingerprints |

The project compiler scans source identifiers and emits direct methods for all matching receivers. Concrete return classes remain available even if gameplay never names them. Only explicitly named classes need their own zero-argument allocation path. Other wrappers inherit the existing-ID path. Direct calls in Ruby compile to numeric slots. The host follows the native class's ancestors and caches the matching Godot method bind. Godot supplies omitted defaults. Indexed properties insert the declared index. A native property with a private accessor uses the generated property name.

Each call owns a stack of Variants. Ruby releases its frame in `ensure`. A synchronous signal can reenter Ruby and consume its own arguments without overwriting the outer call. Native values include packed and typed arrays, dictionaries, math types and opaque RID, Callable and Signal handles. The depth limit rejects cyclic containers. Public signatures live in `bindings.rbs`. Only the tested integer getter subset feeds the pinned compiler via `spinel.rbs`.

The generator compares script paths and contents before parsing again. `scripts.sha256` marks successful generation for the binding metadata. `ruby-sources.sha256` changes only with project sources. The builder caches native objects and a macOS precompiled header, and overlaps independent native work with Ruby compilation.

## Script instances and signals

`src/ruby.cpp` reads the Inspector declarations from source in editor placeholders. At runtime the bridge checks that the actual node derives from the requested script base. The template selects the concrete class. For a script on a broader ancestor, generated modules provide missing native calls below Ruby methods in the lookup chain. An override can call `super`. Attachment registration shares a typed path with lookup so the compiler includes script classes in its dispatch tables.

One registry in each gameplay module resolves IDs to live wrappers and scripts. Detachment removes the script from future lookups. Existing references still point to the native ID. Signal handlers live in Ruby arrays on the owning script. A bound token routes each native signal through a dedicated frame with zero to five arguments. Multiple blocks share one connection. A separate source leaving the tree disconnects its subscriptions. Detach disconnects the owner's remaining connections.

`src/module_gc.c` inserts a guarded trace step in a private build of the pinned collector before sweep. The source in the installed runtime stays unchanged. At collection time, `src/lifetime.h` follows actual parent links. A detached Ruby-created root defines a group. A live member preserves the whole group, including script state. Tracing drains marks until references between groups stop adding live objects. Unreachable branches and native references are retired after the outermost callback. The host checks the current parent again before queueing a free. Borrowed trees follow Godot ownership. A final collection at last detach releases native references before a module swap.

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
