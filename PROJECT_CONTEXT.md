# Godot games in Ruby

I want to build Godot 4 games with `.rb` scripts. The experience I'm after is similar to C# in Godot. I want to attach a Ruby file to a node, edit it, press Play, and see the game run. Performance matters enough that I'm happy to compile Ruby to C and then to native code before Play and during export. I don't want to write C glue for each gameplay script.

## Current milestone

Multi-class binding discovery and the playable platformer acceptance test are complete. Use mise-managed Godot 4.8 stable, the pinned official godot-cpp revision in `build.sh`, and Spinel 2026.12.22.1. On this Apple Silicon Mac, the matching source is already in `../spinel` at revision `955e161b`. See README.md for build instructions and source overrides.

- F5 runs `demo/platformer.tscn`. Arrow keys move and Space jumps. The CharacterBody2D script in `demo/platform_player.rb` uses generated Input methods, velocity, floor contacts and move_and_slide in `_physics_process(delta)`.
- `demo/main.tscn` has a plain Control with `main.rb` attached. It displays a frame counter and elapsed seconds. Every attachment owns a Ruby object held in a GC-traced registry until detach or destruction.
- Open `demo/player.tscn` and press F6. A regular Node2D moves right at 120 pixels per second. Its `player.rb` reuses a Vector2 and calls `translate` with a distance computed by `lib/movement.rb` via `require_relative`.
- The Ruby editor language supports creating and loading scripts. Node2D attachment, saving and reopening were verified headlessly. The GDScript editor plugin builds before Play. Three tests run as Ruby SceneTree scripts. A GDScript test independently drives and observes the platformer.

## How the code fits together

- `build.sh` obtains `build/extension_api.json` from Godot, builds the godot-cpp subset in `src/profile.json`, compiles Ruby to C and links a GDExtension. Generated files stay under ignored `build/`.
- `src/bindings.py` walks class inheritance and generates Ruby wrappers, Spinel FFI declarations and typed C++ calls in `build/bindings.rb` and `build/bindings.inc`. The binding targets (`TARGETS`) are independent of the script bases (`BASES`). Discovery and emission share the conversions in `TYPES`. Vector2 values cross as two numbers. Native calls resolve Godot instance IDs and check their type.
- `src/generate.py` discovers Control, Node2D, CharacterBody2D and SceneTree scripts, hashes Ruby sources including helpers, and generates lifecycle dispatch. Plain helpers stay out of the script registry.
- `src/ruby.cpp` handles editor integration, resource loading, script instances and callbacks. `src/game.rb` and `src/ruby.cpp` still contain handwritten Node, Label and SceneTree helpers. `src/runtime.c` catches Spinel exceptions.

## Godot 4.8 coverage

Run `./build.sh --coverage` for the complete report in `build/coverage.txt`. Of 1,069 classes, 711 declare at least one compatible method or property. Signature checks accept 9,090 of 17,205 methods and 2,649 of 4,270 properties. The enabled build generates 234 methods and 49 properties across CanvasItem, Node2D, CollisionObject2D, PhysicsBody2D, CharacterBody2D, Input and Engine. The last two are singletons.

Supported values include bool, int, float, String, StringName, Vector2, Vector2i, Vector3 and Color. Numeric and boolean defaults now enable both Node2D move_local methods and optional input parameters. Static, virtual, variadic, unsupported default expressions, indexed properties and invalid accessors remain excluded. See `build/bindings-skipped.txt` for the enabled classes. General object arguments, enums, arrays, dictionaries and Variant still need conversions.

## Verification on macOS arm64

The native build uses `libgodot-cpp.macos.template_debug.arm64.a`, Apple Clang, GNU make and a dynamic library. A clean build and headless import succeeded. The counter test and motion tests at 30 and 120 fixed FPS passed before and after discovery. The Linux x86-64 build path remains in place and was not run on this Mac.

Seven generator tests passed. The headless platformer test at 30, 60 and 120 fixed FPS verified gravity, movement, stopping, jumping, rejection of a midair jump, ledge landing, falling and wall contact. The bindings test also exercises inherited visibility, integer and color properties, singleton calls and string results. The compiled `check_bindings.rb` rotated the player 90 degrees, translated it globally from (10, 20) to (13, 16), and verified that local (1, 0) mapped to (13, 17). An unchanged rebuild preserved generated files, objects and library timestamps and skipped compilation and linking. In an isolated build, doubling only the movement helper's speed produced x=250 instead of x=130 after one second, triggering the expected motion assertion. See README.md for the test commands.

Signals, exports and comparative performance benchmarks remain future work. Performance relative to GDScript or C# remains unmeasured.

## References

- [Spinel host library documentation](https://github.com/matz/spinel/blob/master/docs/spin.md) and the matching local release's `docs/spin.md` and `test/ext/`
- [Godot GDExtension overview](https://docs.godotengine.org/en/stable/engine_details/engine_api/gdextension/what_is_gdextension.html)
- [ScriptLanguageExtension](https://docs.godotengine.org/en/stable/classes/class_scriptlanguageextension.html) and [ScriptExtension](https://docs.godotengine.org/en/stable/classes/class_scriptextension.html)
- [EditorPlugin](https://docs.godotengine.org/en/stable/classes/class_editorplugin.html) and [EditorExportPlugin](https://docs.godotengine.org/en/stable/classes/class_editorexportplugin.html)
