# Ruby scripts for Godot 4.8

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

The bridge accepts zero arguments or one Node2D or Area2D argument. Multiple blocks share one native connection, which is removed on script detach or node destruction. See `demo/coin.rb` and `demo/hazard.rb` for gameplay examples.

## Binding coverage

Run `./build.sh --coverage` to scan the full Godot class API without compiling. `build/coverage.txt` lists compatible and declared counts per class, enabled targets, type frequencies, and exclusion reasons. A compatible signature still needs a compiled class and a way to obtain its receiver. The report counts inherited members once at their declaration.

To enable another class, add it to `TARGETS` in `src/bindings.py` and ensure `src/profile.json` includes it or a subclass. Singleton methods are generated as class methods, for example `Godot::Input.get_axis("ui_left", "ui_right")`. New attachable bases also need lifecycle and editor support.

## Performance on Apple Silicon

After the first build and macOS template setup, run `python3 -B benchmarks/run.py`. It exports temporary release projects for Ruby and typed GDScript, plus C# when the local .NET kit is present. Results go to `build/bench/results.json`. See the [benchmark report](benchmarks/README.md) for the .NET setup, baseline comparison, profiler, memory run and limitations. No benchmark scripts enter the demo.

On an M1 Pro with Godot 4.8, five processes per build gave these median wall times. The platformer interval includes physics and the input driver. Headless intervals do not predict rendered frame rates.

| Work | Ruby 8.4 | Ruby 8.5 | Typed GDScript | C# |
| --- | ---: | ---: | ---: | ---: |
| 500,000 numeric steps | 2.27 ms | 2.25 ms | 10.64 ms | 2.24 ms |
| 50,000 position read/write pairs | 4.75 ms | 4.86 ms | 3.13 ms | 1.66 ms |
| 2,000 callbacks in one frame | 847 µs | 133 µs | 171 µs | 95 µs |
| 20,000 signal deliveries | 11.99 ms | 3.56 ms | 2.31 ms | 1.97 ms |
| Platformer physics interval | 76 µs | 76 µs | 76 µs | 76 µs |

Compiled Ruby is competitive for scalar simulation and ordinary platformer logic. The bridge now interns fixed callback names once and identifies SceneTree owners at attachment. The example game's median stayed flat. In tight loops reuse Ruby vectors and keep intermediate state local. C# was about 11× faster for fresh vectors and 2.9× faster for position pairs. Profile binding traffic and signal volume before choosing a frame budget.

## Run the tests

```sh
python3 -B -m unittest discover -s tests
./build.sh
python3 -B tests/check_exports.py
python3 -B tests/check_iteration.py
python3 -B tests/check_reload.py
python3 -B tests/check_auto_reload.py
# Apple Silicon with the matching export template and English editor UI
python3 -B tests/check_macos_export.py
mise exec -- godot --headless --path demo --script check_exports.rb
mise exec -- godot --headless --path demo --script check_bindings.rb
mise exec -- godot --headless --path demo --script check.rb
mise exec -- godot --headless --path demo --script check_stream.rb --fixed-fps 60
for fps in 30 60 120; do
    mise exec -- godot --headless --path demo --script check_platformer.gd --fixed-fps "$fps" || exit 1
    mise exec -- godot --headless --path demo --script check_motion.rb --fixed-fps "$fps" || exit 1
done
```

Run the tests with the demo scenes at their checked-in defaults. The automatic reload test starts a headless editor and uses Play in a disposable project. It checks both save paths, movement, jumping, defaults, helper edits, failure recovery, overlapping saves, process identity, physics progress, signals and forced GC. It reports save-to-first-physics-tick latency and resident memory. The Inspector test edits a temporary copy, reopens it in another editor process and runs it with the same native library. The iteration test times four warm builds, checks object reuse and exercises live Inspector updates, external edits, error navigation and recovery in a disposable platformer. The generator tests use synthetic API data. The GDScript platformer test drives input and independently observes the native body controlled by compiled Ruby. The streaming test cycles through 500 sections, forces GC before pickups and checks attachment counts after teardown. The five Ruby tests run as Godot::SceneTree scripts and exit with status 1 on failure. The bindings test checks global translation and a rotated unit vector. The counter test checks independent instances, pause/resume, GC, detach/reattach and elapsed time. The movement test sets the starting position, exercises Vector2 copies and transforms, forces GC and checks displacement against the actual elapsed simulation time after crossing one second.

## How it works

- `build.sh` dumps the mise-managed Godot API to `build/extension_api.json` on first build and when mise.toml changes. Delete the JSON to force a refresh. The build uses the pinned godot-cpp revision and the class profile in `src/profile.json`.
- `src/bindings.py` selects binding classes with `TARGETS` independently of attachable script bases. `TYPES` defines conversions for bool, int, float, String, StringName, Vector2, Vector2i, Vector3 and Color. Numeric and boolean literal defaults are supported. Public instance methods can also return void. Properties reuse validated getter and setter methods. Generated Ruby and Spinel FFI live in `build/bindings.rb`, typed godot-cpp wrappers in `build/bindings.inc`, and exclusions with reasons in `build/bindings-skipped.txt`.
- Godot 4.8 exposes 30 compatible Node2D methods including `global_translate`, `apply_scale`, `look_at` and `get_angle_to`. All ten local and global variants of `position`, `rotation`, `rotation_degrees`, `scale` and `skew` are read/write. Node or Transform2D values exclude three methods and two properties. Use `get_node_2d(path)` for a typed reference. Generated calls resolve a non-owning Godot instance ID and check its type. Vector2 arguments cross as two numbers. Results are copied immediately from a reusable buffer into independent Ruby values. Use `self.position = value` to write a changed vector back.
- Rufo and clang-format format the complete bindings using `.rufo` and `.clang-format`. Changes to the API, generator, formatter pins in `mise.toml` or either style file trigger regeneration. Only changed formatted files are rewritten. Gameplay edits reuse cached bindings without running either formatter.
- `src/generate.py` scans demo Ruby files outside addons and hidden directories. It generates `build/entry.rb` and `build/scripts.inc` for lifecycle dispatch. A content digest tracks scripts and helpers, including renames and deletions. Unchanged generated files keep their timestamps.
- `src/ruby.cpp` registers the language, creates editor placeholders and dispatches runtime callbacks. Ruby hashes retain one object per attachment until detach or owner destruction. `src/runtime.c` catches Spinel exceptions. The original path-based node lookup, Label and SceneTree helpers remain in `src/game.rb` and `src/ruby.cpp`.

## Prototype limits

Control, Node2D, Area2D and CharacterBody2D support `_ready`, `_process(delta)` and `_physics_process(delta)`. SceneTree supports `_initialize`, `_process(delta)` and explicit `quit(code)`. Keep callbacks on the main thread. Each attachable file needs one uniquely named top-level subclass with a single-line declaration and ordinary method definitions. Spinel validates syntax at build time. Enums, general object references, containers, Variant, arbitrary signal signatures, other export targets and debugging remain open.
