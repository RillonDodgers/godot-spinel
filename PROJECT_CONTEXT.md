# Godot games in Ruby

I want to build Godot 4 games with `.rb` scripts. The experience I'm after is similar to C# in Godot. I want to attach a Ruby file to a node, edit it, press Play, and see the game run. Performance matters enough that I'm happy to compile Ruby to C and then to native code before Play and during export. I don't want to write C glue for each gameplay script.

## Current milestone

Automatic Node2D binding discovery is complete. Use mise-managed Godot 4.8 stable, the pinned official godot-cpp revision in `build.sh`, and Spinel 2026.12.22.1. On this Apple Silicon Mac, the matching source is already in `../spinel` at revision `955e161b`. See README.md for build instructions and source overrides.

- `demo/main.tscn` has a plain Control with `main.rb` attached. It displays a frame counter and elapsed seconds. Every attachment owns a Ruby object held in a GC-traced registry until detach or destruction.
- Open `demo/player.tscn` and press F6. A regular Node2D moves right at 120 pixels per second. Its `player.rb` reuses a Vector2 and calls `translate` with a distance computed by `lib/movement.rb` via `require_relative`.
- The Ruby editor language supports creating and loading scripts. Node2D attachment, saving and reopening were verified headlessly. The GDScript editor plugin builds before Play. Both integration tests run directly as Ruby SceneTree scripts.

## How the code fits together

- `build.sh` obtains `build/extension_api.json` from Godot, builds the godot-cpp subset in `src/profile.json`, compiles Ruby to C and links a GDExtension. Generated files stay under ignored `build/`.
- `src/bindings.py` walks class inheritance and generates Ruby wrappers, Spinel FFI declarations and typed C++ calls in `build/bindings.rb` and `build/bindings.inc`. The binding targets (`TARGETS`) are independent of the script bases (`BASES`). Discovery and emission share the conversions in `TYPES`. Vector2 values cross as two numbers. Native calls resolve Godot instance IDs and check their type.
- `src/generate.py` discovers Control, Node2D and SceneTree scripts, hashes Ruby sources including helpers, and generates lifecycle dispatch. Plain helpers stay out of the script registry.
- `src/ruby.cpp` handles editor integration, resource loading, script instances and callbacks. `src/game.rb` and `src/ruby.cpp` still contain handwritten Node, Label and SceneTree helpers. `src/runtime.c` catches Spinel exceptions.

## Godot 4.8 coverage

- Node2D contributes 28 of 33 declared methods, including 20 accessors and `apply_scale`, `get_angle_to`, `global_translate`, `look_at`, `rotate`, `to_global`, `to_local` and `translate`. Ten of twelve properties are read/write, covering local and global position, rotation, rotation in degrees, scale and skew.
- `build/bindings-skipped.txt` records each exclusion. Both `move_local_*` methods have a defaulted bool. The two transform setters and two transform properties need Transform2D. `get_relative_transform_to_parent` takes a Node and returns Transform2D.
- Only public instance methods with supported arguments and results qualify. Static, virtual, variadic and defaulted calls are skipped. Indexed properties and mismatched or unavailable accessors are skipped. Read-only properties keep just their getter. Ruby keywords and handwritten helper names are reserved.

## Verification on macOS arm64

The native build uses `libgodot-cpp.macos.template_debug.arm64.a`, Apple Clang, GNU make and a dynamic library. A clean build and headless import succeeded. The counter test and motion tests at 30 and 120 fixed FPS passed before and after discovery. The Linux x86-64 build path remains in place and was not run on this Mac.

The five generator tests passed. The compiled `check_bindings.rb` rotated the player 90 degrees, translated it globally from (10, 20) to (13, 16), and verified that local (1, 0) mapped to (13, 17). An unchanged rebuild preserved generated files, objects and library timestamps and skipped compilation and linking. In an isolated build, doubling only the movement helper's speed produced x=250 instead of x=130 after one second, triggering the expected motion assertion. See README.md for the test commands.

Physics callbacks, signals, exports and comparative performance benchmarks remain future work. Performance relative to GDScript or C# remains unmeasured.

## References

- [Spinel host library documentation](https://github.com/matz/spinel/blob/master/docs/spin.md) and the matching local release's `docs/spin.md` and `test/ext/`
- [Godot GDExtension overview](https://docs.godotengine.org/en/stable/engine_details/engine_api/gdextension/what_is_gdextension.html)
- [ScriptLanguageExtension](https://docs.godotengine.org/en/stable/classes/class_scriptlanguageextension.html) and [ScriptExtension](https://docs.godotengine.org/en/stable/classes/class_scriptextension.html)
- [EditorPlugin](https://docs.godotengine.org/en/stable/classes/class_editorplugin.html) and [EditorExportPlugin](https://docs.godotengine.org/en/stable/classes/class_editorexportplugin.html)
