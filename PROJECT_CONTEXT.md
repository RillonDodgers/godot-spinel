# Godot games in Ruby

I want to build Godot 4 games with `.rb` scripts. The experience I'm after is similar to C# in Godot. I want to attach a Ruby file to a node, edit it, press Play, and see the game run. Performance matters enough that I'm happy to compile Ruby to C and then to native code before Play and during export. I don't want to write C glue for each gameplay script.

## Current milestone

The first generated bindings milestone is complete. Use mise-managed Godot 4.8 stable, the pinned official godot-cpp revision in `build.sh`, and installed Spinel 2026.12.22.1. Use the existing source in `~/Downloads/spinel-2026.12.22.1`. Avoid cloning Spinel. See README.md for first-build instructions on Linux x86-64.

- `demo/main.tscn` has a plain Control with `main.rb` attached. It displays a frame counter and elapsed seconds. Every attachment owns a Ruby object held in a GC-traced registry until detach or destruction.
- Open `demo/player.tscn` and press F6. A regular Node2D moves right at 120 pixels per second. Its `player.rb` reuses a Vector2 and calls `translate` with a distance computed by `lib/movement.rb` via `require_relative`.
- The Ruby editor language supports creating and loading scripts. Node2D attachment, saving and reopening were verified headlessly. The GDScript editor plugin builds before Play. Both integration tests run directly as Ruby SceneTree scripts.
- The previous review confirmed that a helper-only speed edit changed motion and that temporarily adding `rotation_degrees` to the property list generated Ruby and native accessors. Those edits were isolated tests. The repository still uses the original lists.

## How the code fits together

- `build.sh` obtains `build/extension_api.json` from Godot, builds the godot-cpp subset in `src/profile.json`, compiles Ruby to C and links a GDExtension. Generated files stay under ignored `build/`.
- `src/bindings.py` walks class inheritance and generates Ruby wrappers, Spinel FFI declarations and typed C++ calls in `build/bindings.rb` and `build/bindings.inc`. The current explicit lists select four Node2D methods and four properties. Vector2 values cross as two numbers. Native calls resolve Godot instance IDs and check their type.
- `src/generate.py` discovers Control, Node2D and SceneTree scripts, hashes Ruby sources including helpers, and generates lifecycle dispatch. Plain helpers stay out of the script registry.
- `src/ruby.cpp` handles editor integration, resource loading, script instances and callbacks. `src/game.rb` and `src/ruby.cpp` still contain handwritten Node, Label and SceneTree helpers. `src/runtime.c` catches Spinel exceptions.

## Next milestone — discover compatible methods and properties

Replace the per-member `METHODS` and `PROPERTIES` lists in `src/bindings.py` with discovery driven by Godot's schema and the types the generator can marshal. Start with Node2D as the enabled binding target. Keep class selection separate from the set of attachable script bases. The design should let future types and classes reuse the same rules.

1. Centralize argument and return conversions. Start with `float` and `Vector2`, plus `void` for returns. Use the same support rules for discovery and emission.
2. Walk the selected class's public instance methods. Skip unsupported types, default arguments, static, virtual and variadic methods until explicitly supported. Record each skipped member and its reason in a deterministic report under `build/`. Unexpected generator errors should still fail the build.
3. Generate properties from their declared accessor names and types. Validate getter and setter signatures, omit unsupported indexed properties, avoid duplicate accessor emission and handle name collisions with Ruby or handwritten wrappers. Never invent setters for read-only properties.
4. Keep output ordering stable and avoid rewriting unchanged files. Preserve helper-only rebuilds, native object lifetime checks, and Vector2 copy semantics.

### Acceptance checks

- Demonstrate a newly discovered method and property in compiled Ruby, for example `global_translate` and `rotation_degrees`. Assert observable results in a headless test without adding either name to a generator allowlist.
- Add generator tests covering compatible members, mismatched accessors, duplicate prevention and skipped signatures. For example, `move_local_x` has a defaulted bool argument and `set_transform` needs Transform2D. Verify a second unchanged build does no unnecessary recompilation.
- Run the existing tests from the repository root.

```sh
./build.sh
mise exec -- godot --headless --path demo --script check.rb
for fps in 30 120; do
    mise exec -- godot --headless --path demo --script check_motion.rb --fixed-fps "$fps" || exit 1
done
```

Update the README and this context with discovered coverage, exclusions and verification results. Physics callbacks, signals, exports and comparative performance benchmarks are later milestones. Performance relative to GDScript or C# remains unmeasured.

## References

- [Spinel host library documentation](https://github.com/matz/spinel/blob/master/docs/spin.md) and the matching local release's `docs/spin.md` and `test/ext/`
- [Godot GDExtension overview](https://docs.godotengine.org/en/stable/engine_details/engine_api/gdextension/what_is_gdextension.html)
- [ScriptLanguageExtension](https://docs.godotengine.org/en/stable/classes/class_scriptlanguageextension.html) and [ScriptExtension](https://docs.godotengine.org/en/stable/classes/class_scriptextension.html)
- [EditorPlugin](https://docs.godotengine.org/en/stable/classes/class_editorplugin.html) and [EditorExportPlugin](https://docs.godotengine.org/en/stable/classes/class_editorexportplugin.html)
