# Ruby scripts for Godot 4.8

Attach a Ruby script to a Godot node, edit it and press Play. Spinel compiles Ruby to C and the build produces native code before Play. The Apple Silicon source build also compiles gameplay during export. Generated bindings let gameplay scripts call Godot without writing C glue for each script.

[Build](#first-build-on-apple-silicon-or-linux-x86-64) · [Attach a script](#attach-a-script) · [Binding coverage](#binding-coverage) · [Tests](#run-the-tests) · [Architecture](docs/architecture.md) · [Roadmap](docs/roadmap.md)

## Install the editor addon

Choose a ZIP for Windows x86_64, Linux x86_64 or macOS arm64 from [GitHub Releases](https://github.com/RillonDodgers/godot-spinel/releases) and follow the [installation guide](docs/addon.md). The addon supports editor Play only. See [packaging and verification](docs/packaging.md).

## Editor setup

Install the pinned Ruby and Spinel tools before opening Godot. Spinel Build resolves `mise` on the editor's PATH. If the desktop session has a different PATH, set **Editor Settings → Spinel → Build → Mise Path** to the absolute executable path. Play checks the pins offline and reports missing tools in the Spinel Build panel. After changing a compiler, the next build refreshes the project cache.

## Run the demo on Windows x64

Install mise, the [Spinel mise plugin](https://github.com/RillonDodgers/mise-spinel), MSYS2 UCRT64 GCC and G++, Git and uv. From PowerShell in the repository root, run:

```powershell
mise install
mise run play
```

The Windows build uses the installed Spinel runtime. Run `mise run editor` and press F5 after editing Ruby scripts. Gameplay builds separately from the bridge. Live reload is unavailable on Windows.

## First build on Apple Silicon or Linux x86-64

Install mise, Spinel 2026.12.22.1 and Ruby with RubyGems. Use the Ruby version pinned in `mise.toml`. SCons runs through uv, and clang-format uses uv or pipx. On macOS install Xcode Command Line Tools and GNU make (`gmake`). Linux uses GCC, G++ and GNU make. Have the matching Spinel source tree in `../spinel` or `~/Downloads/spinel-2026.12.22.1`. The Downloads copy takes priority. For another location set `SPINEL_SRC` before the first build.

From the repository root, review and trust the mise configuration if prompted. The first build downloads pinned godot-cpp sources using authenticated GitHub CLI when installed, or Git otherwise.

```sh
mise install
mise run play
```

Both Play and the editor build automatically. Use `mise tasks` to list the commands. Close Godot before cleaning and restart it after updating the native bridge.

| Command | Result |
| --- | --- |
| `mise run build` | Compile optimized gameplay and the editor bridge |
| `mise run play` | Build and run the platformer |
| `mise run editor` | Build and open Godot with the Play hook enabled |
| `mise run package` | Build the native editor ZIP and checksum in `build/` |
| `mise run test-package` | Build and test the extracted ZIP in temporary projects |
| `mise run test` | Run the [Unix regression suite](#run-the-tests) |
| `mise run test --display --jobs 4` | Include the native mouse check and run up to four isolated integration suites concurrently |
| `mise run benchmark` | Compare standalone games on Apple Silicon |
| `mise run coverage` | Write the binding report to `build/coverage.txt` |
| `mise run export` | Build and verify `build/Platformer.app` on Apple Silicon |
| `mise run ios` | Export the [Spinel Pulse iPhone example](docs/ios.md) to Xcode on Apple Silicon |
| `mise run clean` | Remove generated code, objects and libraries. Keep dependencies, measurements and exported apps |

## Try the demos

Run `mise run play` or open the project with `mise run editor` and press F5. The default scene is `platformer.tscn`. Move with **Left/Right** and jump with **Space**. Jump up through green platforms, collect coins and ingots, and avoid red spikes. Hitting spikes returns you to the beginning of that section with your score and inventory intact. The robot is a CharacterBody2D. Its movement, gravity and jump logic live in `demo/platform_player.rb`.

Open `main.tscn` and press F6 for the original Ruby counter.

Open `player.tscn` and press F6 to run the movement demo. A regular Node2D with `player.rb` attached moves the arrow right at 120 pixels per second. While it runs, edit and save `demo/lib/movement.rb` to try another speed.

## Export a standalone Mac game

On Apple Silicon, complete the first build above and install the **Godot 4.8 stable** standard export templates on the development Mac. In Godot use **Editor → Manage Export Templates**. Only `~/Library/Application Support/Godot/export_templates/4.8.stable/macos.zip` is needed for this target. Keep Spinel Build enabled and start the editor from a shell with the same tools on PATH as for Play. Restart the editor after upgrading the plugin and native bridge.

1. Save the scripts and scenes. Open **Project → Export** and select the included **macOS** preset.
2. Click **Export Project**, choose an `.app` path outside `demo/` and uncheck **Export With Debug** for release. Both settings compile optimized Ruby. The first export also builds the release godot-cpp archive.
3. Move the entire app anywhere and open it. The player needs no separate Godot, Ruby, Spinel or mise installation.

After the first build, these commands export, verify and open the release app from the repository root.

```sh
mise run export
open build/Platformer.app
```

The plugin builds a separate release bridge and optimized game under `demo/addons/godot_spinel/.export/`. The GDExtension descriptor places both in `Contents/Frameworks`. The preset exports all resources so scenes spawned by Ruby paths remain available. The PCK contains short markers at the original `.rb` paths. Script attachments, base classes, methods and Inspector defaults use compiled metadata. Ruby source text is unavailable at runtime. Names, literal values and export declarations can still be visible in the binaries.

If compilation fails, look for the first Ruby file and line in **Spinel Build** or the CLI output. Godot 4.8 also reports a missing `Spinel-build-failed.zip` template. This deliberate error stops the exporter before it clears an existing app. Fix the saved source and export again. Other failures during packaging or signing can still leave incomplete output. Use **Export Project** for the full app. A PCK alone cannot run compiled gameplay.

This preset uses local ad-hoc signing via Apple’s `codesign` with library validation disabled for the bundled dylibs. It targets arm64 only. The native deployment target follows the build toolchain. Only local execution on the build Mac has been tested. Developer ID signing, notarization, Gatekeeper handling for downloaded copies and other platforms remain future work.

## Edit and play

Press **F5**. The plugin builds saved Ruby scripts before starting the game. On Windows, save an edit and press F5 again to start a new process.

On Linux and macOS, while playing, change the default speed in `demo/platform_player.rb` from `360.0` to `600.0` and save in Godot or an external editor. Keep moving while Spinel compiles. On success the current scene restarts in the same game process. Position, score and Ruby instance state reset. Saved scene overrides still take precedence over changed defaults.

Rapid saves are grouped. If you save during a build, the plugin discards the outdated result and builds the latest files. The Output panel reports builds and module generations. On a compiler error, **Spinel Build** shows the compiler output. Click the first recognized Ruby file and line to jump to it. The running scene keeps going and the previous library stays intact. Fix the error and save to retry automatically. If the initial build fails, fix it and press Play again.

Automatic reload requires an editor Play session with the debugger connected, a saved scene and a writable project filesystem supporting hard links. It watches saved `.rb` files, including helpers, outside hidden directories and the top-level `addons` directory. Unsaved buffers and scene-only edits do not trigger builds. Standalone command-line runs do not watch files.

## Attach a script

The Spinel Build plugin sets two-space indentation for `.rb` tabs in Godot’s script editor. You can leave **Convert Indent on Save** enabled. GDScript keeps your editor settings.

1. Select a runtime node without a script, then choose Attach Script and select Ruby.
2. For CharacterBody2D, load `res://platform_player.rb` and add a collision shape. For Node2D, load `res://player.rb`. For Control, enter `res://main.rb` and click Load. Give the Control a Label child named `Label`.
3. To create a new script, use a new path such as `res://status.rb` and click Create. Keep the generated class name unique and put your code in `_ready`, `_process(delta)` or `_physics_process(delta)`.
4. Save the script and scene. Use F5 or `mise run play` to build and run the saved changes.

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
| `platformer.tscn` | Platformer | Platform Spacing, Platform Height, Platforms Per Section, Spawn Ingots, Score Prefix |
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

The 1280×720 playfield has a continuous 180-pixel floor. `demo/platformer.rb` builds deterministic sections as you move, keeping the current section and up to two neighbors on each side. Backtracking regenerates the platforms and skips collected coins and ingots. The live scene count is bounded. The pickup history stores one key per pickup for the life of the run.

The three HUD slots show the iron, copper and gold stacks in a per-run Ruby `Inventory` (`demo/lib/inventory.rb`). Each `Ingot` reports a stable section and platform key to `Platformer`, which adds one item and updates its label. The pickups and HUD share the Polygon2D scene `demo/ingot_icon.tscn`. Each pickup uses the tint of its matching HUD icon. Disable **Spawn Ingots** to play the coin-only route.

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

Use `get_node(path)` for required children and `get_node_or_null(path)` for optional children. A missing required node raises `RuntimeError`. The optional form returns `nil`. Both resolve paths relative to the receiver. On a SceneTree script, paths start at the root window.

```ruby
get_node("HUD/Score").text = score.to_s
camera = get_node_or_null("Player/Camera")
camera.zoom = Godot::Vector2.new(2.0, 2.0) if camera
get_node("Player/Sprite").flip_h = true
```

Lookups, method returns and signal arguments reuse the attached Ruby instance. You can call `get_node("Player").respawn(false)` and read its native `position` through the same object. An unscripted node resolves to its concrete Godot class.

Open `animation.tscn` and press F6 to try a child button, AnimatedSprite2D and one-shot timer. The attached Ruby script owns the blocks. A child leaving the tree disconnects its subscriptions. Connect again if you add it back.

```ruby
def _ready
  sprite = get_node("Sprite")
  timer = get_node("Timer")
  get_node("Play").pressed.connect do
    sprite.play
    timer.start
  end
  timer.timeout.connect { sprite.stop }
end
```

Blocks receive the arguments declared by Godot, including multi-argument signals. Multiple blocks share one native connection, which is removed on script detach or node destruction. See `demo/coin.rb` and `demo/hazard.rb` for gameplay examples.

## Binding coverage

Alpha.2 exposes Node and all 267 runtime descendants from Godot 4.8. The [coverage report](docs/coverage.md) lists every class and separates native calls from virtual callbacks. Run `mise run coverage` to regenerate the inventory in `build/coverage.txt`. The complete public signatures are in `build/bindings.rbs` and in the packaged SDK.

**Migrating from alpha.1** — Remove `SPINEL_PROFILE`. Replace typed helpers such as `get_label` and `get_node_2d` with one of the two lookups above. To check for a specific type, use `is_a?` explicitly. Restart the editor after replacing the addon. The gameplay ABI changed.

### Construct and manipulate nodes

```ruby
class World < Godot::Node3D
  def _ready
    shape = Godot::BoxMesh.new
    shape.size = Godot::Vector3.new(1.0, 2.0, 1.0)
    cube = Godot::MeshInstance3D.new
    cube.name = "Cube"
    cube.mesh = shape
    add_child(cube)
  end
end
```

Ruby manages newly constructed, unparented nodes. Parenting transfers lifetime to the parent. Removing a Ruby-created root makes that branch eligible for collection again. A Ruby reference to any child keeps the detached hierarchy alive. Nodes obtained from Godot stay borrowed. Freeing a parent also frees its children, regardless of who created them. Use `queue_free` for explicit deletion. Resources use Godot reference counting.

Generated scripts inherit the concrete node class. For a reusable script you can choose a compatible ancestor. Ruby methods take precedence. Calling `super` reaches the generated native method even when the concrete class supplies it.

```ruby
# Attach this reusable script to a Camera3D.
class FollowCamera < Godot::Node3D
  def make_current
    puts "Selecting camera"
    super
  end
end
```

Use `Godot::Vector3::Axis::AXIS_X` for a built-in enum and `Godot::Node::ProcessMode::PROCESS_MODE_DISABLED` for a class enum. Flags use integers. NodePath and StringName use strings. Arrays, packed arrays, typed arrays and dictionaries cross the bridge as Ruby arrays and hashes. Assign edited values back to the property. RID, Callable and Signal values can be passed back to the engine.

## Performance on Apple Silicon

To measure compilation and save-to-first-tick latency on Apple Silicon, run `mise exec -- ruby benchmarks/profiles.rb` after the first build. See the [compilation report](benchmarks/compilation.md) for the historical alpha.1 comparison. See the [alpha.2 test timings](benchmarks/alpha.2.md) and run `mise run feedback` to measure locally.

After the first build and macOS template setup, run `mise run benchmark`. It exports temporary release projects for Ruby and typed GDScript, plus C# when the local .NET kit is present. Results go to `build/bench/results.json`. See the [benchmark report](benchmarks/README.md) for the .NET setup, baseline comparison, profiler, memory run and limitations. No benchmark scripts enter the demo.

## Run the tests

The Ruby suites use Minitest. The full suite also uses the `rbs` gem and CLI. Install missing dependencies with `mise exec -- gem install minitest rbs`.

| Command | What it runs |
| --- | --- |
| `mise run unit` | Fast generator and build rules without Godot |
| `mise run focus bindings` | Cached scene check after a small edit |
| `mise run focus runtime` | Script delegation, construction, conversions and ownership |
| `ruby tests/run.rb --node Camera3D` | One generated constructor and identity check |
| `ruby tests/run.rb --family Camera3D` | A class and all of its runtime descendants |
| `mise run feedback` | First run and three warm samples, recorded in `build/test-times.json` |
| `mise exec -- ruby tests/unit/test_packaging.rb` | Packaging rules without a native build or Godot |
| `mise exec -- ruby tests/unit/test_packaging.rb -n test_checksum_uses_archive_basename_and_two_spaces` | One named Minitest case |
| `mise run test` | Unit tests, build CLI checks, a build and the integration suites |
| `mise run test --display --jobs 4` | Include the native mouse check and run up to four isolated integration suites concurrently |
| `mise run test-package` | Build the ZIP and test the extracted add-on in offline projects on any supported host |
| `mise exec -- ruby tests/package.rb` | Test the existing ZIP without rebuilding it |

Use Linux or Apple Silicon for the full suite because the project helper creates symlinks. Leave demo scenes at their checked-in defaults. The runner stops after a failing suite. It covers generation, Ruby signatures, Inspector overrides, build caching, automatic reload, module swaps, the generated node matrix and gameplay. Movement and platformer checks run at 30, 60 and 120 FPS.

Use `mise run test --display` to include the mouse mode check on a native display. The standalone export check runs on Apple Silicon when the Godot 4.8 macOS template is installed and requires an English editor UI. The runner reports skipped checks. See [test isolation](docs/architecture.md#test-isolation) for fixture and cache handling.

## Prototype limits

Runtime node scripts support `_ready`, `_process(delta)` and `_physics_process(delta)`. SceneTree supports `_initialize`, `_process(delta)` and `quit(code)`. Keep callbacks on the main thread. Each attachable file needs one uniquely named top-level subclass with a single-line declaration. Use direct method calls so Spinel can compile them. Other Godot virtual callbacks, editor-only classes and native pointer parameters are outside the alpha.2 binding surface. Alpha.3 will expand behavioral verification.

## Contributing

See [how Godot runs compiled Ruby](docs/architecture.md) for the generator, bridge, reload and export implementation. The [roadmap](docs/roadmap.md) lists proposed work and acceptance checks. Use `git log --oneline` for project history or `git log -p -- src/bindings.rb` to trace changes to the generator.
