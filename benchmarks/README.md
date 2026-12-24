# Compiled gameplay on Apple Silicon

## Reproduce the comparison

Use the [first build and arm64 export prerequisites](../README.md) and run from the repository root. The short command runs five independent processes per language, including C# automatically when the local .NET kit below is present.

```sh
python3 -B benchmarks/run.py
```

For the full 8.5 comparison, add the .NET kit and use this command. It needs the 8.4 commit in local Git history. Omit `cs` to run without .NET. Keep the Mac idle during measurement.

```sh
python3 -B benchmarks/run.py --languages rb84 rb gd cs --name final --profile --soak
```

The runner builds disposable copies and exports standalone release apps. Only build caches are shared. `rb84` reads the original bridge from `16fe44e:src/ruby.cpp`, the sole production source changed in 8.5. Both Ruby variants use the same current fixtures and toolchain. To compare later changes across other production files, run the same suite in both checkouts. Use `--runs N` for a different process count. The order rotates each round. The console shows medians and ranges in microseconds.

Ignored `build/bench/<name>.json` contains machine and tool versions, raw samples including warm-up, operation counts per sample, verified states, percentiles, elapsed microseconds, units per second, GC and RSS. The optional macOS `sample` profile of a separate Ruby run goes to `<name>.sample`. Each optional `<name>-<language>-soak.json` holds a separate process running 20 consecutive platformer worlds with the same checks on each. Treat a failed command as incomplete even if earlier samples were saved.

### Optional .NET setup

Use a .NET 10 SDK on PATH. These commands keep the matching official Godot .NET editor and release template under ignored build output. Run once with an empty `build/net`. The two checksums come from the 4.8-stable release assets.

```sh
(
  set -e
  mkdir -p build/net
  cd build/net
  gh release download 4.8-stable -R godotengine/godot \
    -p '*mono_macos.arm64.zip' -p '*mono_export_templates.tpz'
  shasum -a 256 -c <<'SUMS'
71418f020fb7e90fdf87c8ff5c2dc9c260b650bde52fada4ba55d191cb9e6f22  Godot_v4.8-stable_mono_macos.arm64.zip
f2c760514f465d963bd50a213e3f13c8eac1dd225cd2ed1985f854e80ff79cfd  Godot_v4.8-stable_mono_export_templates.tpz
SUMS
  unzip -q Godot_v4.8-stable_mono_macos.arm64.zip
  unzip -j Godot_v4.8-stable_mono_export_templates.tpz templates/macos.zip
)
```

The C# project uses the editor's local GodotSharp NuGet packages and a custom template. On the test Mac, Godot found mise's SDK for hosting but invoked an older system `dotnet` for publishing. For that specific publish failure the runner supplies the self-contained arm64 ExportRelease payload with PATH's SDK after packaging. This local fallback was exercised here. It changes the app contents after signing and is only for direct benchmark launches. Other export errors fail the run. Standalone `--import` intermittently crashed on editor shutdown in both editor flavors during setup. The suite uses direct export, which also scans the project.

## What the clocks include

- The common GDScript driver uses monotonic engine microseconds. Startup runs from Godot's clock origin to the driver's ready callback, excluding some OS launch work. A fixed 60 Hz simulation runs headless as fast as possible. Frame intervals include the engine loop, driver and physics. They cannot predict rendered FPS, vsync, GPU cost or device thermals.
- Each microbenchmark runs 12 batches, discarding the first three. Numeric simulation integrates a two-variable oscillator with double precision. The two vector loops apply the same recurrence on exactly representable values. Ruby uses mutable objects with floating fields, while Godot and C# have single-precision value vectors. The position loop reads, modifies and writes a live Node2D. These five tests include adding one scripted node and executing its ready callback. Results are read back through its position outside the timer.
- Allocation replaces 100,000 entries in a 256-slot particle ring and sums every survivor. Ruby uses Spinel's pool, GDScript uses RefCounted objects and a typed Array, and C# uses managed classes in an array. This measures their idiomatic lifetime and container costs together.
- The scene batch instantiates a cached PackedScene, attaches it, connects one hidden handler and immediately frees the node 1,000 times. A separate batch emits the zero-argument signal on one connected instance from the common driver. Both include Godot and driver overhead. Gameplay also exercises body arguments.
- For real process callbacks, 2,000 scripted nodes increment a counter. Each publishes its count at tick 300 for validation. Exclude 49 warm-up frames and that final publication frame. An empty frame loop provides a control.
- The scrolling run uses the original Ruby demo and equivalent typed ports on the same scenes. Every 180 physics steps the driver starts the next section, moves, jumps and runs toward a hazard. After 1,800 warm-up steps, 16,200 timed steps include streaming, collisions, HUD updates, signals and respawns. The driver checks the section two ahead each time and hashes rounded positions and score each tick. Every run must yield 100 jumps, 72 resets, 100 points, 100 section checks and hash 666048277. World creation and final teardown fall outside the frame timer.
- The driver rejects incorrect results even in release builds. Python checks state agreement across processes. For each process, the runner computes nearest-rank percentiles after warm-up and throughput using total elapsed time. Summaries use medians across processes, with no timing thresholds. The 1 µs clock especially limits empty-frame precision. RSS is sampled externally with ps about every 100 ms. Short peaks can be missed.

## Measurements on the M1 Pro

macOS 27.0 arm64, Godot 4.8 stable 6b1d9928d (standard and mono), Apple Clang 21, Spinel 2026.12.22.1 at 955e161b, .NET SDK 10.0.400. The bridge and generated gameplay use `-O2`, with contraction off for Spinel and checked integer overflow. Godot uses template_release. C# uses self-contained ExportRelease with JIT. Warm-up reduces first-call costs but cannot guarantee final JIT tiering.

**Elapsed microseconds per batch or frame**, median of five process medians. Smaller is faster. The last two columns divide current Ruby time by the other language's time. A ratio above one means Ruby took longer.

| Work | Ruby 8.4 | Ruby 8.5 | Typed GD | C# | Ruby/GD | Ruby/C# |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 500k oscillator steps | 2,272 | 2,245 | 10,641 | 2,237 | 0.21 | 1.00 |
| 200k new vectors | 3,600 | 3,591 | 4,632 | 332 | 0.78 | 10.82 |
| 200k vector updates | 905 | 900 | 4,294 | 374 | 0.21 | 2.41 |
| 50k position read/write pairs | 4,752 | 4,859 | 3,125 | 1,655 | 1.55 | 2.94 |
| 100k particle replacements | 702 | 693 | 47,135 | 408 | 0.015 | 1.70 |
| 1k scene lifetimes with connection | 7,283 | 5,294 | 4,092 | 5,154 | 1.29 | 1.03 |
| 20k signal deliveries | 11,988 | 3,564 | 2,306 | 1,969 | 1.55 | 1.81 |
| Empty frame | 4 | 3 | 3 | 4 | — | — |
| 2k callbacks per frame | 847 | 133 | 171 | 95 | 0.78 | 1.40 |
| Platformer physics interval | 76 | 76 | 76 | 76 | 1.00 | 1.00 |

The largest allocation ratio is specific to rapidly constructing and releasing scripted RefCounted objects. GDScript can avoid that cost with packed arrays or pooling. C# vector creation is a struct expression, so a JIT can keep the entire recurrence in registers. Spinel emits pooled objects even for this short-lived vector. Creating a new Ruby vector took 4× as long as reusing one. The arithmetic test is the cleanest comparison of native scalar loops.

| Frame results | Ruby 8.4 | Ruby 8.5 | Typed GD | C# |
| --- | ---: | ---: | ---: | ---: |
| Callback p50 range, µs | 837–867 | 133–134 | 169–181 | 95–102 |
| Callback p95 / p99, µs | 972 / 1,070 | 151 / 238 | 195 / 240 | 105 / 119 |
| Million callbacks/s | 2.32 | 14.45 | 11.33 | 20.54 |
| Platformer p50 range, µs | 71–77 | 69–82 | 74–77 | 75–92 |
| Platformer p95 / p99, µs | 148 / 188 | 144 / 181 | 143 / 179 | 145 / 182 |
| 16,200 platformer steps, s | 1.302 | 1.261 | 1.258 | 1.212 |
| Startup to driver, ms | 159 | 157 | 160 | 244 |
| Sampled peak RSS, MiB | 117.8 | 118.2 | 113.6 | 176.4 |

Platformer total times overlapped. Ruby 8.5 ranged from 1.244 to 1.465 seconds and C# from 1.197 to 1.419. There is no clear whole-game win here. Most ticks have just two scripted physics callbacks plus the same engine physics, scene tree and observer. At the other extreme, comparing empty and loaded frames gives roughly 422 ns per Ruby callback before and 65 ns after, including engine dispatch and the counter. The difference of about 357 ns is directly attributable to changing the bridge under this load. The remaining time cannot all be assigned to the bridge.

## Profiling and experiments

- A separate 1 ms macOS sample over the suite showed repeated construction of StringName values, including in ScriptInfo::arity and invoke. Summing inclusive call-tree counts before the stack summary gave 192 constructor and 187 arity observations on the original run, falling to 5 and 5 on the final profile. These overlap, vary by run and include other callers. They are evidence of a hot path, not percentages. The original profile preceded the one-frame correction to the callback timer. The comparison tables use the corrected driver for both versions.
- Interning six fixed method names for the bridge's lifetime and checking frame methods first brought the initial 844 µs callback median to 146 µs. Signal delivery dropped from 11,952 to 3,542 µs. Resolving SceneTree once per attachment brought callbacks to 134 µs in the next retained experiment, at a cost of one borrowed pointer per attachment. The interleaved rerun above confirmed the gains. Overall the corrected medians improved 84% for callbacks, 70% for signals and 27% for scene lifetimes.
- An experiment remembering the active owner's last successful class check still resolved each ID. Position batches went from 4,630 to 4,781 µs with overlapping ranges. We removed that cache. The retained code resolves every binding ID and validates its native type. Position pairs take about 97 ns each in Ruby, 63 ns in GDScript and 33 ns in C#. That includes the engine, result object, conversion and loop work. The measurements do not isolate ID lookup alone.
- Generated C shows direct double arithmetic in the oscillator, boxed constructor inputs and SP_POOL_NEW for vectors, and a per-script registry read after event selection. Each callback passes through the exception boundary in game_init_try. Signal delivery additionally uses Godot callables, slot validation and a Ruby block. The profile did not justify changing registry roots, exception handling, string encoding, GC policy or compiler flags. No Spinel source changes were needed.

## Memory and collection

Each sustained run covered 360,000 physics steps (100 minutes of simulation in 28–30 seconds of wall time), recreating the world every 100 sections. Early RSS is the median at 3–6 seconds, late RSS covers the interval from four seconds to one second before the last sample.

| Single sustained process | Early / late RSS, MiB | Sampled peak, MiB | Collections / full | Cumulative GC, ms |
| --- | ---: | ---: | ---: | ---: |
| Ruby 8.4 | 111.8 / 112.3 | 112.3 | 553 / 70 | 8.55 |
| Ruby 8.5 | 111.3 / 73.7 | 112.0 | 553 / 70 | 9.20 |
| GDScript | 107.6 / 109.3 | 109.5 | — | — |
| C# | 185.9 / 186.1 | 203.3 | 17 / 1 | 187.01 |

Ruby RSS stayed near 112 MiB until about 23 seconds, then dropped sharply. Resident pages can change independently of allocation. There was no sustained upward trend in this sample. This cannot rule out leaks, long-session fragmentation or growth of the pickup history in a single continuously streaming world.

The disposable Ruby build prints existing Spinel collection, full-cycle and collector wall-time totals once, before custom shutdown collection. The C# observer reads generation 0 and 2 counts and total pause duration on exit. These counters have different scopes. In the normal suite including the allocation batches, median Ruby totals were 1,327 collections, 62 full and 2.73 ms, versus 6 generation 0, no generation 2 and 8.69 ms of .NET pauses. GDScript reference counting has no equivalent measurement here. No individual slow frame was attributed to GC.

## Gameplay guidance

Ruby is a reasonable choice for this platformer, numeric simulation and thousands of light callbacks on this machine. Reuse vectors, keep simulation state local and publish finished transforms once where possible. High-volume position changes, fresh vectors and signal fan-out need their own budget. First isolate boxing, allocation and conversion in vector-returning calls and evaluate value specialization or explicit reusable outputs without changing copy semantics. Then measure multi-handler signals and rendered frame pacing on the target hardware. Keep exception safety, identity checks and GC roots in place.

## Editor iteration

One disposable `check_iteration.py` run per bridge on this Mac gave the following wall times. Warm builds reuse the host. The automatic Play comparison uses the recorded 8.4 acceptance result and the current 20-replacement `check_auto_reload.py` run. Small differences are within normal run-to-run variation.

| Operation, ms | 8.4 | 8.5 |
| --- | ---: | ---: |
| Unchanged | 80 | 70 |
| Player edit | 636 | 605 |
| Helper edit | 645 | 607 |
| Exported property edit | 621 | 590 |
| Ordinary save to first new physics tick, median | 865 | 871 |
| Ordinary save, maximum | 969 | 951 |
| Longest observed physics gap | 45 | 42 |

The burst's latest save took 928 ms in 8.5. Play stayed in one game PID. The test covered compiler failure and recovery, editor and external saves, coalescing, signal restoration and GC.
