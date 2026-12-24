# Ruby scripts for Godot 4.8

Open the demo from the repository root with `mise exec -- godot --editor --path demo` after the first build. Open `main.tscn` and press F5. The regular Control has `main.rb` attached. Its Label shows a Ruby greeting, an increasing frame count, and whole seconds accumulated from Godot’s delta.

## First build on Linux x86-64

Requires mise, Git, Python 3, GNU make, gcc/g++, flock, and Spinel 2026.12.22.1 on PATH. This project uses the matching source release in `~/Downloads/spinel-2026.12.22.1`. Set `SPINEL_SRC` to another location if needed. The initial build fetches a pinned official godot-cpp revision and uses mise, uv and SCons to build the required classes. It copies Spinel runtime sources into build/ to compile a position-independent archive.

```sh
./build.sh
mise exec -- godot --headless --path demo --import
mise exec -- godot --headless --path demo --script check.rb
mise exec -- godot --editor --path demo
```

Restart the editor after replacing the extension itself. An editor still running the old SpinelControl demo must be closed without saving that stale scene.

## Attach a script

1. Select a regular Control without a script, then choose Attach Script and select Ruby.
2. To reuse the demo script, enter `res://main.rb` and click Load. Give the Control a Label child named `Label`.
3. To create a new script, use a new path such as `res://status.rb` and click Create. Keep the generated class name unique and put your code in `_ready` or `_process(delta)`.
4. Save the script and scene. The Spinel Build plugin runs `build.sh` before Play. For command-line runs, build manually after edits.

```ruby
class Status < Godot::Control
  def _ready
    get_node("Label").text = "Ready!"
  end
end
```

## Run the Ruby test

From the repository root, run `./build.sh && mise exec -- godot --headless --path demo --script check.rb`. Add `--fixed-fps 60` for a repeatable simulation. The test runs directly as a Godot::SceneTree script. It creates two copies of the main scene, pauses one counter, forces garbage collection, detaches and reattaches a script, and checks the elapsed time shown by the Label. A failure exits with status 1.

## How it works

- `src/ruby.cpp` registers Ruby via godot-cpp. Godot uses placeholder instances in the editor. Runtime attachments receive unique IDs. Each script instance dispatches only the callbacks its Ruby class defines.
- `src/generate.py` scans .rb files under demo/ except addons and hidden directories. Each file must declare one uniquely named Godot::Control or Godot::SceneTree subclass. The generator emits a path table and Spinel dispatch code. Ruby hashes keep objects reachable between calls. Detaching a script or freeing its owner removes the entry.
- `src/game.rb` exposes node lookup, Label text, and the small set of SceneTree and node operations used by the test. A node wrapper stores a path relative to the current Control or the SceneTree root. `src/runtime.c` handles the Spinel exception boundary.

## Prototype limits

Control supports `_ready` and `_process(delta)`. The SceneTree test runner supports `_initialize`, `_process(delta)` and explicit `quit(code)`. Keep callbacks on the main thread. Use one class per file and simple filenames. The generator recognizes ordinary method declarations, without metaprogramming. Spinel validates syntax at build time. Physics callbacks, exports, debugging, and broader API bindings remain open.
