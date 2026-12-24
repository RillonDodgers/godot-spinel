# Godot games in Ruby

I want to build Godot 4 games with `.rb` scripts. The experience I'm after is similar to C# in Godot. I want to attach a Ruby file to a node, edit it, press Play, and see the game run. Performance matters enough that I'm happy to compile Ruby to C and then to native code before Play and during export. I don't want to write C glue for each gameplay script.

## What success looks like

Choose **Attach Script → Ruby** on a Node2D, save `player.rb`, and write something like this. The syntax is a design sketch, not an existing API.

```ruby
class Player < Godot::Node2D
  def _process(delta)
    translate(Godot::Vector2.new(120.0 * delta, 0.0))
  end
end
```

The node moves right at 120 pixels per second. Changing the speed and pressing Play again picks up the edit. A compile error stops the run and points to the Ruby source. Eventually I want Inspector properties, signals, input, physics callbacks, and exported games that run without a separate Ruby installation.

## Current demo

Use the repository’s mise-managed Godot 4.8 stable and the installed Spinel 2026.12.22.1. See README.md for setup and testing. Use the source already in ~/Downloads/spinel-2026.12.22.1 and avoid cloning Spinel.

The demo uses official godot-cpp bindings with a Spinel C runtime bridge. The plain Control in main.tscn has main.rb attached as a RubyScript resource. Headless editor tests exercised Ruby in the Attach Script dialog, loading an existing file and creating a new one. Gameplay tests verified multiple nodes, two separate scripts, and rebuilding an edited script via the editor build hook. The old SpinelControl class is gone.

Each script attachment now has its own Ruby object in a GC-traced registry. main.rb updates the Label with a frame counter and elapsed seconds in _process(delta). check.rb replaces the former GDScript test and runs as a Godot::SceneTree script. Run `./build.sh && mise exec -- godot --headless --path demo --script check.rb`. The test covers two scene instances, pause/resume, forced garbage collection, detach/reattach and delta timing. Only the editor build plugin still uses GDScript.

## What I think we should build next

Build an **automatic Godot API binding generator** and support ordinary Ruby helper files. Start with the moving Node2D example above. Keep the existing Control counter and Ruby test working throughout.

### Where generation stops today

- `src/generate.py` scans demo scripts and generates `build/entry.rb` and `build/scripts.inc` for lifecycle dispatch. It expects one uniquely named Control or SceneTree subclass per file. A plain Ruby helper currently fails discovery.
- `src/game.rb` contains handwritten wrappers and Spinel FFI declarations. `src/ruby.cpp` implements the corresponding Godot calls, script resources, editor integration and instance callbacks. `src/runtime.c` catches Ruby exceptions at the native boundary.
- `build.sh` builds a restricted set of godot-cpp classes from `src/profile.json`, compiles Ruby to C, and links the extension. The editor plugin calls it before Play. Keep generated files under the ignored `build/` directory.

### First implementation

1. Get the API schema from the pinned Godot binary. From the repository root run `mkdir -p build && (cd build && mise exec -- godot --headless --dump-extension-api)`. Inspect `build/extension_api.json` for class inheritance, methods, properties, enums, and built-in types.
2. Generate a small, explicit set of Ruby classes, methods and property accessors, matching Spinel FFI declarations, and typed C++ wrappers using godot-cpp. Start with Node2D, Vector2, translate and position. Handle value conversion and Godot object lifetimes explicitly. Expand the build profile as needed. Make unsupported signatures visible.
3. Generalize script discovery, templates, base-type reporting and callback dispatch so a regular Node2D can accept a Ruby script. Check for hardcoded Control assumptions in the editor and runtime.
4. Allow plain Ruby helpers such as `demo/lib/movement.rb` via `require_relative`. Keep helpers out of the attachable script registry. Make helper edits and generated binding changes trigger rebuilds, including edits that leave the script list unchanged.
5. Add a headless Ruby test that runs the moving node for a known duration at two fixed frame rates and checks its position within a tolerance. Verify a helper-only edit changes the result. Re-run the original counter test and check the editor can attach and reopen the Node2D script.

The first milestone is complete when the moving example works without handwritten per-method bindings and both tests pass. Later priorities include physics callbacks, Input, signals, exported properties, build diagnostics, game exports and release benchmarks. Measure computation separately from the cost of calls into Godot. Performance relative to GDScript and C# remains unmeasured.

## References

- [Spinel host library documentation](https://github.com/matz/spinel/blob/master/docs/spin.md) and the matching local release's `docs/spin.md` and `test/ext/`
- [Godot GDExtension overview](https://docs.godotengine.org/en/stable/engine_details/engine_api/gdextension/what_is_gdextension.html)
- [ScriptLanguageExtension](https://docs.godotengine.org/en/stable/classes/class_scriptlanguageextension.html) and [ScriptExtension](https://docs.godotengine.org/en/stable/classes/class_scriptextension.html)
- [EditorPlugin](https://docs.godotengine.org/en/stable/classes/class_editorplugin.html) and [EditorExportPlugin](https://docs.godotengine.org/en/stable/classes/class_editorexportplugin.html)
