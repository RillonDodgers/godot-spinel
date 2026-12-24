# How Godot runs compiled Ruby

See the [README](../README.md) for setup, gameplay examples and tests. Paths below are relative to the repository root.

## Generation and build

`build.sh` dumps the Godot API to `build/extension_api.json` on first build and when `mise.toml` changes. Delete the JSON to force a refresh. The build compiles the subset of godot-cpp selected by `src/profile.json`.

| Source | Responsibility | Generated files under `build/` |
| --- | --- | --- |
| `src/bindings.py` | Walk inheritance, validate signatures and emit Ruby, Spinel FFI and typed C++ wrappers | `bindings.rb`, `bindings.inc`, `bindings-skipped.txt` |
| `src/api_coverage.py` | Apply discovery rules across the entire API with `./build.sh --coverage` | `coverage.txt` |
| `src/generate.py` | Discover scripts and generate lifecycle dispatch | `entry.rb`, `scripts.inc` |
| `src/exports.py` | Infer Inspector types from literal defaults and supply accessor metadata to the generator | Included in `entry.rb` and `scripts.inc` |

`TARGETS` selects classes with generated members. `BASES` selects script bases independently. Discovery and emission share the conversions in `TYPES`. Properties reuse validated accessor methods. Generated calls resolve a non-owning instance ID and check its native type. Vector2 arguments cross as two numbers. Ruby copies returned values immediately from a reusable buffer.

Rufo and clang-format run when the API, generator, formatter pins or style files change. Only changed outputs are rewritten. The script digest includes helpers, renames and deletions outside addons and hidden directories. Plain helpers stay out of the attachment registry.

Spinel 2026.12.22.1 rejects `--incremental` with `--ext-init`. The build caches bindings, native objects and a macOS precompiled header. Independent native work overlaps Ruby compilation. Both links finish before publication, then each library is replaced atomically. Gameplay edits only relink `libgame`.

## Script instances and signals

`src/ruby.cpp` registers the language, loads scripts and dispatches callbacks. Editor placeholders read Inspector declarations from source. Keep their declaration pattern and inherited name exclusions in sync with `src/exports.py`. Runtime instances use compiled accessors. Scene files store overrides.

`src/game.rb` and `src/ruby.cpp` provide handwritten Node, Label and SceneTree helpers. Ruby registries retain one script instance per attachment. `Godot.resolve_node_2d` reuses that instance for typed lookups, spawned scenes and signal arguments. Rebinding it would reset its connections. Relative lookups use the receiver’s native ID even when another script makes the call.

Each attached script holds its signal blocks in GC-traced Ruby objects. Godot binds a slot number to a method on the owner. The bridge dispatches event 5 with that slot and an optional Node2D instance ID. Detach disconnects the native callables and removes the script from both registries.

## Reload during Play

The editor plugin in `demo/addons/godot_spinel/plugin.gd` polls Ruby content hashes every 40 ms and debounces saves for 75 ms. One worker runs `build.sh --editor --watch`. The editor rechecks sources before accepting results and coalesces pending saves. Stop discards outstanding results. A new Play or plugin shutdown joins the worker.

Editor and CLI builds share a lock. `src/build_native.py` compares paths and change times across generation and compilation. Concurrent edits invalidate Spinel’s cache and return status 75 for a retry. Watch builds refuse a stale bridge, link a fresh file and return the installed module’s SHA-256.

The editor sends `spinel:reload` through the debugger. `RubyLanguage::_frame` pins the library with a temporary hard link and verifies the digest before unloading the scene. It keeps the PackedScene and requests scene recreation with the accepted module. Compilation failures leave the scene running. A rejected load recreates the scene with the previous module.

## Module lifetime

- The GDExtension loads `libspinel`. Its exported `gs_*` bindings serve the private Spinel kernel in `libgame`. The only public gameplay entry is `spinel_game` in `src/module.cpp`. Bump `GAME_ABI` in `src/scripts.h` for incompatible binding or dispatch changes.
- `RubyLanguage.reload_gameplay()` opens a fresh copy of the installed module on the main thread between scenes. The bridge checks ABI and host identity, initializes the candidate and advances the generation for cached script metadata. All Ruby attachments must be gone. A Ruby SceneTree script itself counts as an attachment.
- The pinned runtime lacks a shutdown API. `src/module_gc.c` builds the collector from the matching source so it can release the private mark stack and mapped slab after a final collection. The host restores fault handlers and `src/runtime.c` restores the thread’s alternate stack. Recheck these internals when updating Spinel. Background workers, profiling hooks, user finalizers and arbitrary external resources have not been validated for unload.

The bridge owns cached callback names from scene initialization through shutdown. Keep them outside `libgame` so they survive replacement. The cached SceneTree pointer is borrowed from the attachment owner. `src/runtime.c` catches Spinel exceptions.

## macOS export

The export plugin runs `build.sh --export` synchronously. Release builds omit debugger capture and module replacement. Keep the demo test exclusions in the export preset aligned with `src/generate.py`. Export all resources so dynamically loaded PackedScenes remain available.

In Godot 4.8, the export callback returns void. Reporting an error alone leaves the export running. On build failure the plugin temporarily selects an impossible template path under `project.godot` and restores the original option in `_export_end`. The exporter tries to open the template before clearing the destination. Recheck this ordering when upgrading Godot and run `python3 -B tests/check_macos_export.py`.

## References

- [Spinel host library documentation](https://github.com/matz/spinel/blob/master/docs/spin.md) and the matching local release's `docs/spin.md` and `test/ext/`
- [Godot GDExtension overview](https://docs.godotengine.org/en/stable/engine_details/engine_api/gdextension/what_is_gdextension.html)
- [ScriptLanguageExtension](https://docs.godotengine.org/en/stable/classes/class_scriptlanguageextension.html) and [ScriptExtension](https://docs.godotengine.org/en/stable/classes/class_scriptextension.html)
- [EditorPlugin](https://docs.godotengine.org/en/stable/classes/class_editorplugin.html) and [EditorExportPlugin](https://docs.godotengine.org/en/stable/classes/class_editorexportplugin.html)
