# Ruby scripts for Godot 4.8

Attach a Ruby script to a Godot node, edit it and press Play. Spinel compiles Ruby to C and the build produces native code before Play and during export. Generated bindings let gameplay scripts call Godot without writing C glue for each script.

[Build](#first-build-on-apple-silicon-or-linux-x86-64) · [Attach a script](#attach-a-script) · [Binding coverage](#binding-coverage) · [Tests](#run-the-tests) · [Architecture](docs/architecture.md) · [Roadmap](docs/roadmap.md)

## Try the demos

After building, run `mise exec -- godot --path demo` or open the project with `mise exec -- godot --editor --path demo` and press F5. The default scene is `platformer.tscn`. Move with **Left/Right** and jump with **Space**. Jump up through green platforms, collect yellow squares and avoid red blocks. Hitting red returns you to the beginning of that section with your score intact. The white rectangle is a CharacterBody2D. Its movement, gravity and jump logic live in `demo/platform_player.rb`.

Open `main.tscn` and press F6 for the original Ruby counter.

Open `player.tscn` and press F6 to run the movement demo. A regular Node2D with `player.rb` attached moves the arrow right at 120 pixels per second. While it runs, edit and save `demo/lib/movement.rb` to try another speed.

## First build on Apple Silicon or Linux x86-64

Use mise, Python 3, Bash and Spinel 2026.12.22.1 on PATH. On macOS install Xcode Command Line Tools and GNU make (`gmake`). Linux uses GCC, G++ and GNU make (`make`). The initial build fetches a pinned godot-cpp revision with authenticated GitHub CLI if installed, or Git otherwise. It uses mise, uv and SCons to build the required classes.

Run `mise install` from the repository root to install Godot, Rufo and clang-format. The formatter backends use Ruby with RubyGems and either uv or pipx. The generator tests use the same tools.

The build copies matching Spinel runtime sources into `build/runtime` and compiles a position-independent archive. It looks in `~/Downloads/spinel-2026.12.22.1` and then `../spinel`. Set `SPINEL_SRC` to override both paths.

```sh
./build.sh
mise exec -- godot --headless --path demo --import
mise exec -- godot --headless --path demo --script check.rb
mise exec -- godot --editor --path demo
```

Restart Godot once after updating the native editor bridge. Subsequent gameplay and export edits work in the same editor session.

## Export a standalone Mac game

On Apple Silicon, complete the first build above and install the **Godot 4.8 stable** standard export templates on the development Mac. In Godot use **Editor → Manage Export Templates**. Only `~/Library/Application Support/Godot/export_templates/4.8.stable/macos.zip` is needed for this target. Keep Spinel Build enabled and start the editor from a shell with the same tools on PATH as for Play. Restart the editor after upgrading the plugin and native bridge.

1. Save the scripts and scenes. Open **Project → Export** and select the included **macOS** preset.
2. Click **Export Project**, choose an `.app` path outside `demo/` and uncheck **Export With Debug** for release. Both settings compile optimized Ruby. The first export also builds the release godot-cpp archive.
3. Move the entire app anywhere and open it. The player needs no separate Godot, Ruby, Spinel, Python or mise installation.

After the first build, these commands export, verify and open the release app from the repository root.

```sh
mise exec -- godot --headless --path demo --export-release macOS "$PWD/build/Platformer.app"
codesign --verify --deep --strict build/Platformer.app
open build/Platformer.app
```

Godot runs `./build.sh --export` automatically. It builds a separate release bridge and optimized game under `demo/addons/godot_spinel/.export/`. The GDExtension descriptor places both in `Contents/Frameworks`. The preset exports all resources so scenes spawned by Ruby paths remain available. The PCK contains short markers at the original `.rb` paths. Script attachments, base classes, methods and Inspector defaults use compiled metadata. Ruby source text is unavailable at runtime. Names, literal values and export declarations can still be visible in the binaries.

If compilation fails, look for the first Ruby file and line in **Spinel Build** or the CLI output. Godot 4.8 also reports a missing `Spinel-build-failed.zip` template. This deliberate error stops the exporter before it clears an existing app. Fix the saved source and export again. Other failures during packaging or signing can still leave incomplete output. Use **Export Project** for the full app. A PCK alone cannot run compiled gameplay.

This preset uses local ad-hoc signing via Apple’s `codesign` with library validation disabled for the bundled dylibs. It targets arm64 only. The native deployment target follows the build toolchain. Only local execution on the build Mac has been tested. Developer ID signing, notarization, Gatekeeper handling for downloaded copies and other platforms remain future work.

## Edit and play

Press **F5**. The plugin runs `./build.sh --editor` before starting the game. While playing, change the default speed in `demo/platform_player.rb` from `360.0` to `600.0` and save in Godot or an external editor. Keep moving while Spinel compiles. On success the current scene restarts in the same game process. Position, score and Ruby instance state reset. Saved scene overrides still take precedence over changed defaults.

Rapid saves are grouped. If you save during a build, the plugin discards the outdated result and builds the latest files. The Output panel reports builds and module generations. On a compiler error, **Spinel Build** shows the compiler output. Click the first recognized Ruby file and line to jump to it. The running scene keeps going and the previous library stays intact. Fix the error and save to retry automatically. If the initial build fails, fix it and press Play again.

Automatic reload requires an editor Play session with the debugger connected, a saved scene and a writable project filesystem supporting hard links. It watches saved `.rb` files, including helpers, outside hidden directories and the top-level `addons` directory. Unsaved buffers and scene-only edits do not trigger builds. Standalone command-line runs do not watch files.

Use `./build.sh --editor --timing` for a breakdown of generation, Spinel, native compilation and linking. Editor builds use `-O0` for the generated game C and reuse a precompiled Spinel header on macOS. Run `./build.sh` for optimized gameplay (`-O2`). Each mode caches its own game object and switching modes relinks the library.

## Gameplay module replacement

Godot loads `libspinel`, the permanent language and bindings bridge. It loads `libgame` at runtime for the compiled Ruby code, script table and private Spinel kernel. Both libraries live in `demo/addons/godot_spinel/` with a `.dylib` suffix on macOS and `.so` on Linux. Run `./build.sh` and restart the editor once when upgrading the bridge.

To exercise the replacement test after building, run `python3 -B tests/check_reload.py`. It builds two versions in a temporary project and runs one Godot process. The test alternates the player’s horizontal velocity between 360 and 800 pixels per second over 42 swaps, reusing the same PackedScene. It also checks an incompatible module, signal connections, pickups and forced GC.

The experimental `RubyLanguage.reload_gameplay()` method is for the main thread between scenes. Free every Ruby attachment first and wait for queued deletions. A live attachment returns `ERR_BUSY`. The bridge validates the new module and initializes it before retiring the previous one. A rejected module leaves the previous code available. Instantiate the scene again after a successful swap. Ruby state is recreated. This test uses single-threaded gameplay with no background tasks or custom signal handlers.

## Attach a script

The Spinel Build plugin sets two-space indentation for `.rb` tabs in Godot’s script editor. You can leave **Convert Indent on Save** enabled. GDScript keeps your editor settings.

1. Select a Control, Node2D, Area2D or CharacterBody2D without a script, then choose Attach Script and select Ruby.
2. For CharacterBody2D, load `res://platform_player.rb` and add a collision shape. For Node2D, load `res://player.rb`. For Control, enter `res://main.rb` and click Load. Give the Control a Label child named `Label`.
3. To create a new script, use a new path such as `res://status.rb` and click Create. Keep the generated class name unique and put your code in `_ready`, `_process(delta)` or `_physics_process(delta)`.
4. Save the script and scene. The Spinel Build plugin runs `build.sh` before Play. For command-line runs, build manually after edits.

```ruby
class Status < Godot::Control
  def _ready
    get_node("Label").text = "Ready!"
  end
end
```

## Inspector properties

Open `platformer.tscn`, select **Player**, change **Speed** from 360 to 180, save and press F5. The player moves at half speed. Inspector overrides are stored per node in the scene. Changing just a value needs no Ruby compilation.

```ruby
class PlatformPlayer < Godot::CharacterBody2D
  export :speed, default: 360.0
  export :jump_force, default: 760.0
  export :gravity, default: 1700.0
end
```

Use `speed` to read a property and `self.speed = 400.0` to change it at runtime. Scene overrides are available by `_ready`. Declare one export per line in the class body, with a literal decimal float, integer, boolean or plain quoted string. Names must be unique and avoid inherited Godot members and Ruby helpers. Save to refresh the Inspector. Try adding `export :tuning, default: 2.0` to PlatformPlayer, changing its default, then removing it. Compatible overrides on other fields survive. For external edits, return to Godot to refresh attached scripts in the active scene. Open script tabs use Godot’s normal reload and conflict handling.

| Scene | Node | Properties |
| --- | --- | --- |
| `platformer.tscn` | Player | Speed, Jump Force, Gravity |
| `platformer.tscn` | Platformer | Platform Spacing, Platform Height, Platforms Per Section, Score Prefix |
| `coin.tscn` | Coin | Coin Value |
| `hazard.tscn` | Hazard | Restart From Start |

Generation clamps the platform count to 0–6, base height to 60–220 pixels, and spacing to fit the section. The hazard checkbox switches respawn from the current section to the beginning of the level.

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

Node2D supports `global_translate`, `apply_scale`, `look_at` and `get_angle_to`. Vector getters return independent copies. After changing a vector, write it back with `self.position = value`.

## Signals and scrolling terrain

The 1280×720 playfield has a continuous 180-pixel floor. `demo/platformer.rb` builds deterministic sections as you move, keeping the current section and up to two neighbors on each side. Backtracking regenerates the platforms and skips collected coins. The live scene count is bounded. The score history stores one key per pickup for the life of the run.

Ruby scripts can connect blocks to their own generated signals. The hazard can call the player directly:

```ruby
class Hazard < Godot::Area2D
  export :restart_from_start, default: false

  def _ready
    body_entered.connect do |body|
      body.respawn(restart_from_start) if body.is_a?(PlatformPlayer)
    end
  end
end
```

Signal arguments, `get_node_2d(path)` and `spawn_scene(...)` return the existing Ruby script instance when one is attached. For example, `get_node_2d("Player").speed = 180.0` changes the live player's exported property. Nodes without a Ruby attachment get a native `Godot::Node2D` wrapper. Fresh lookups reflect script changes. The generic `get_node(path)` helper still returns a path-based Node reference.

Use `get_control`, `get_label`, `get_camera_2d`, `get_sprite_2d`, `get_animated_sprite_2d`, `get_base_button`, `get_button` and `get_timer` for more specific bindings. Like `get_node_2d`, these resolve relative to the receiver and return `nil` for a missing, freed or wrong-type node. A compatible Ruby attachment is reused. If the script declares a broader base, the lookup returns a typed wrapper for the same native ID and leaves the script connected.

```ruby
get_label("HUD/Score").set_text(score.to_s)
get_camera_2d("Player/Camera").zoom = Godot::Vector2.new(2.0, 2.0)
get_sprite_2d("Player/Sprite").flip_h = true
```

Open `animation.tscn` and press F6 to try a child button, AnimatedSprite2D and one-shot timer. The attached Ruby script owns the blocks. A child leaving the tree disconnects its subscriptions. Connect again if you add it back.

```ruby
def _ready
  sprite = get_animated_sprite_2d("Sprite")
  timer = get_timer("Timer")
  get_base_button("Play").pressed.connect do
    sprite.play
    timer.start
  end
  timer.timeout.connect { sprite.stop }
end
```

The bridge accepts zero arguments or one Node2D or Area2D argument. Multiple blocks share one native connection, which is removed on script detach or node destruction. See `demo/coin.rb` and `demo/hazard.rb` for gameplay examples.

## Binding coverage

The [coverage report](docs/roadmap.md) tracks 18 classes in the default demo and 93 in the optional expanded build. Both include Input and Engine as singletons. Supported values include bool, int, float, String, StringName, Vector2, Vector2i, Vector3, Color, Rect2 and Transform2D. Composite getters return independent copies. Use `Godot::Rect2.new(position, size)` or `Godot::Transform2D.new(x_axis, y_axis, origin)` with Vector2 arguments.

Enums and flags have scoped integer constants. Combine flags with `|`.

```ruby
player.motion_mode = Godot::CharacterBody2D::MotionMode::MOTION_MODE_FLOATING
jumping = Godot::Input.is_key_pressed(Godot::Key::KEY_SPACE)
button.button_mask = Godot::MouseButtonMask::MOUSE_BUTTON_MASK_LEFT | Godot::MouseButtonMask::MOUSE_BUTTON_MASK_RIGHT
```

Node and Control references borrow native IDs. Texture2D and KinematicCollision2D results are retained by the script whose callback obtained them. Null results become `nil`. A freed or wrong-type argument raises `TypeError`. Each attachment holds one reference per distinct resource until detach. For frequent collision queries, call `hit.release` after reading the result to avoid accumulating resources. This drops the attachment's shared hold on that ID, including for other wrappers. Godot may still own the resource, for example through `sprite.texture`.

The build writes the full generated declarations to `build/bindings.rbs`. Spinel imports the tested integer getter subset from `build/spinel.rbs`. See [signature validation](docs/architecture.md#generation-and-build).

Run `./build.sh --coverage` to scan the full Godot class API without compiling. `build/coverage.txt` lists compatible and declared counts per class, enabled targets, type frequencies, and exclusion reasons. A compatible signature still needs a compiled class and a way to obtain its receiver. The report counts inherited members once at their declaration.

### Choose a binding profile

The default `demo` keeps the small build. Use `ui` for Range, ProgressBar and ColorRect, `probe` to add Polygon2D and RayCast2D, or `expanded` for the larger UI, 2D and singleton batches. From the same shell, run

```sh
export SPINEL_PROFILE=expanded
./build.sh --coverage
./build.sh
mise exec -- godot --editor --path demo
```

The editor inherits the profile for Play, reload and export. Close Godot before switching profiles because the native bridge changes. Remove uses of optional APIs, run `unset SPINEL_PROFILE` and rebuild to return to the demo. Profiles share the installed library paths.

```ruby
get_progress_bar("HUD/Health").value = 75.0
get_color_rect("HUD/Fill").color = Godot::Color.new(1, 0, 0, 1)
get_ray_cast_2d("Ray").force_raycast_update
Godot::InputMap.has_action("ui_left")
```

Edit `FAMILIES` and `PROFILES` in [selection.py](src/selection.py) to try another batch. A trailing `+` includes runtime descendants. Typed child access and singleton calls do not add script attachment bases. See the [measured costs and exclusions](docs/roadmap.md#expanded-build-results).

## Performance on Apple Silicon

After the first build and macOS template setup, run `python3 -B benchmarks/run.py`. It exports temporary release projects for Ruby and typed GDScript, plus C# when the local .NET kit is present. Results go to `build/bench/results.json`. See the [benchmark report](benchmarks/README.md) for the .NET setup, baseline comparison, profiler, memory run and limitations. No benchmark scripts enter the demo.

## Run the tests

```sh
python3 -B -m unittest discover -s tests
./build.sh
python3 -B tests/check_rbs.py  # requires the Ruby rbs gem and CLI
python3 -B tests/check_families.py  # five-class probe, removal and cache checks
SPINEL_PROFILE=expanded python3 -B tests/check_families.py
python3 -B tests/check_exports.py
python3 -B tests/check_iteration.py
python3 -B tests/check_reload.py
python3 -B tests/check_auto_reload.py
# Apple Silicon with the matching export template and English editor UI
python3 -B tests/check_macos_export.py
mise exec -- godot --headless --path demo --script check_exports.rb
mise exec -- godot --headless --path demo --script check_bindings.rb
mise exec -- godot --headless --path demo --script check_animation.gd --fixed-fps 60
mise exec -- godot --headless --path demo --script check_resources.gd --fixed-fps 60
# Native display required to change and restore mouse mode
mise exec -- godot --path demo --resolution 160x100 --script check_mouse.rb
mise exec -- godot --headless --path demo --script check.rb
mise exec -- godot --headless --path demo --script check_stream.rb --fixed-fps 60
for fps in 30 60 120; do
    mise exec -- godot --headless --path demo --script check_platformer.gd --fixed-fps "$fps" || exit 1
    mise exec -- godot --headless --path demo --script check_motion.rb --fixed-fps "$fps" || exit 1
done
```

Run the tests with the demo scenes at their checked-in defaults. The automatic reload test starts a headless editor and uses Play in a disposable project. It checks both save paths, movement, jumping, defaults, helper edits, failure recovery, overlapping saves, process identity, physics progress, signals and forced GC. It reports save-to-first-physics-tick latency and resident memory. The Inspector test edits a temporary copy, reopens it in another editor process and runs it with the same native library. The iteration test times four warm builds, checks object reuse and exercises live Inspector updates, external edits, error navigation and recovery in a disposable platformer. The generator tests use synthetic API data. The GDScript platformer test drives input and independently observes the native body controlled by compiled Ruby. The streaming test cycles through 500 sections, forces GC before pickups and checks attachment counts after teardown. The Ruby tests run as Godot::SceneTree scripts and exit with status 1 on failure. The bindings test checks transforms, typed children, signal preservation and freed IDs. The counter test checks Control sizing, independent instances, pause/resume, GC, detach/reattach and elapsed time. The movement test sets the starting position, exercises Vector2 copies and transforms, forces GC and checks displacement against the actual elapsed simulation time after crossing one second.

## Prototype limits

Control, Label, Camera2D, Sprite2D, AnimatedSprite2D, BaseButton, Button, Timer, Node2D, Area2D and CharacterBody2D support `_ready`, `_process(delta)` and `_physics_process(delta)`. SceneTree supports `_initialize`, `_process(delta)` and explicit `quit(code)`. Keep callbacks on the main thread. Each attachable file needs one uniquely named top-level subclass with a single-line declaration and ordinary method definitions. Spinel validates syntax at build time. Additional object types, containers, Variant, arbitrary signal signatures, other export targets and debugging remain open.

## Contributing

See [how Godot runs compiled Ruby](docs/architecture.md) for the generator, bridge, reload and export implementation. The [roadmap](docs/roadmap.md) lists proposed work and acceptance checks. Use `git log --oneline` for project history or `git log -p -- src/bindings.py` to trace changes to the generator.
