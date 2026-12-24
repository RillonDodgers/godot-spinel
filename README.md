# Ruby scripts for Godot 4.8

Open the demo from the repository root with `mise exec -- godot --editor --path demo` after the first build. Open `main.tscn` and press F5. The regular Control has `main.rb` attached. Its Label shows a Ruby greeting, an increasing frame count, and whole seconds accumulated from Godot’s delta.

Open `player.tscn` and press F6 to run the movement demo. A regular Node2D with `player.rb` attached moves the arrow right at 120 pixels per second. Edit `demo/lib/movement.rb` and press F6 again to try another speed.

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

1. Select a regular Control or Node2D without a script, then choose Attach Script and select Ruby.
2. For Node2D, load `res://player.rb`. For Control, enter `res://main.rb` and click Load. Give the Control a Label child named `Label`.
3. To create a new script, use a new path such as `res://status.rb` and click Create. Keep the generated class name unique and put your code in `_ready` or `_process(delta)`.
4. Save the script and scene. The Spinel Build plugin runs `build.sh` before Play. For command-line runs, build manually after edits.

```ruby
class Status < Godot::Control
  def _ready
    get_node("Label").text = "Ready!"
  end
end
```

## Ruby helpers and movement

```ruby
require_relative "lib/movement"

class Player < Godot::Node2D
  def _process(delta)
    translate(Godot::Vector2.new(Movement.distance(delta), 0.0))
  end
end
```

The demo reuses a Vector2 allocated in `initialize` to avoid allocating one every frame. Helpers can define ordinary Ruby classes or modules. Spinel follows literal `require_relative` paths at compile time. Only files declaring a supported Godot subclass enter the attachment registry.

## Run the Ruby tests

```sh
./build.sh
mise exec -- godot --headless --path demo --script check.rb
for fps in 30 120; do
    mise exec -- godot --headless --path demo --script check_motion.rb --fixed-fps "$fps" || exit 1
done
```

Both tests run as Godot::SceneTree scripts and exit with status 1 on failure. The counter test checks independent instances, pause/resume, GC, detach/reattach and elapsed time. The movement test sets the starting position, exercises Vector2 copies and transforms, forces GC and checks displacement against the actual elapsed simulation time after crossing one second.

## How it works

- `build.sh` dumps the mise-managed Godot API to `build/extension_api.json` on first build and when mise.toml changes. Delete the JSON to force a refresh. The build uses the pinned godot-cpp revision and the class profile in `src/profile.json`.
- `src/bindings.py` walks the schema's parent classes, Vector2 members and constructor, method signatures and property accessors. Edit `METHODS` and `PROPERTIES` to select more calls. Unsupported selected signatures fail generation. Outputs are `build/bindings.rb` for Ruby and Spinel FFI and `build/bindings.inc` for typed godot-cpp calls.
- Node2D supports `translate`, `rotate`, `to_local`, `to_global`, and read/write `position`, `global_position`, `rotation` and `scale` with their getter and setter methods. Use `get_node_2d(path)` for a typed reference. Generated calls resolve a non-owning Godot instance ID and check its type. Vector2 arguments cross as two numbers. Results are copied immediately from a reusable buffer into independent Ruby values. Use `self.position = value` to write a changed vector back.
- `src/generate.py` scans demo Ruby files outside addons and hidden directories. It generates `build/entry.rb` and `build/scripts.inc` for lifecycle dispatch. A content digest tracks scripts and helpers, including renames and deletions. Unchanged generated files keep their timestamps.
- `src/ruby.cpp` registers the language, creates editor placeholders and dispatches runtime callbacks. Ruby hashes retain one object per attachment until detach or owner destruction. `src/runtime.c` catches Spinel exceptions. The original path-based node lookup, Label and SceneTree helpers remain in `src/game.rb` and `src/ruby.cpp`.

## Prototype limits

Control and Node2D support `_ready` and `_process(delta)`. SceneTree supports `_initialize`, `_process(delta)` and explicit `quit(code)`. Keep callbacks on the main thread. Each attachable file needs one uniquely named top-level subclass with a single-line declaration and ordinary method definitions. Spinel validates syntax at build time. The generator currently handles a selected subset of float and Vector2 signatures. Physics callbacks, exports, debugging and broader API coverage remain open.
