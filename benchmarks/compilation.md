# Compilation and Play on Apple Silicon

With eight scripts, median save-to-first-tick latency fell **63% for expanded** (2,165 to 795 ms) and **36% for demo** (1,227 to 785 ms). The median CLI gameplay edit gap narrowed from 890 to 53 ms. Most of the savings came from Spinel. Expanded Ruby binding input fell from 504,515 to 42,750 bytes, cutting median compiler peak RSS from 146 to 42 MiB.

## Reproduce

After the [first build](../README.md#first-build-on-apple-silicon-or-linux-x86-64), run this from the repository root on an idle Apple Silicon Mac.

```sh
mise exec -- python3 -B -m benchmarks.profiles
```

The [driver](profiles.py) prints median and nearest-rank p95 pairs and saves raw samples, summaries, machine details, versions, coverage and binary sizes in `build/profiles.json`. Use `--samples 20` for a longer run, `--extra 0` for just the base workload or `--output PATH` to keep separate reports. Each script count runs under both profiles. A clean project starts with local godot-cpp sources, the dumped API and a prebuilt Spinel runtime. It has fresh generated headers, objects, archives and libraries. OS file caches stay warm.

The eight-script workload includes the seven demo scripts and SignalProbe. The larger workload adds 32 compiled Node2D subclasses with physics callbacks using the same position and vector API. The extra nodes are never instantiated, so the running platformer is unchanged. Headless Play uses the real editor plugin. A temporary observer runs after the player and verifies a new scene ID, the same game PID and the expected horizontal velocity on the first physics tick after each save. Restart time starts at the debugger request and is included in save-to-tick latency. The latter also includes detection, debounce, the watch build and module loading.

CLI edits alternate a movement multiplier, a helper constant and an Inspector default independently. The driver checks for compiler and linker work on edits, bridge reuse and untouched outputs on unchanged builds. A separate release build changes gameplay again and targets the optimized game and release bridge. This measures native build time, excluding app packaging and signing.

## Measurements

Apple M1 Pro, 16 GiB, macOS 27.0 arm64, Godot 4.8 stable, Spinel 2026.12.22.1, Apple Clang 21.0.0, Python 3.15.2 and godot-cpp `7d69bf2`. The baseline uses the sources at `e4146d2` with phase timing added to the driver. The same harness measured both versions. The initial six-edit check before implementation gave 987 ms for demo and 1,961 ms for expanded, of which 683 and 1,631 ms were spent in Spinel. The tables use a separate comparison with all stages instrumented.

### Edit latency

Times are median / p95 in milliseconds across six samples per row and configuration. With six samples the p95 is the slowest observation. Small differences should be treated as noise.

| Measurement | Demo before | Demo after | Expanded before | Expanded after |
| --- | ---: | ---: | ---: | ---: |
| Save to first tick | 1,227 / 1,331 | 785 / 805 | 2,165 / 2,500 | 795 / 849 |
| Restart within Play | 22 / 32 | 29 / 32 | 31 / 41 | 23 / 32 |
| Gameplay edit | 970 / 978 | 500 / 518 | 1,859 / 1,931 | 552 / 597 |
| Helper edit | 969 / 987 | 500 / 519 | 1,957 / 2,186 | 570 / 593 |
| Inspector default | 968 / 982 | 506 / 515 | 1,958 / 2,101 | 571 / 580 |
| Unchanged | 63 / 65 | 57 / 58 | 62 / 75 | 57 / 58 |

### Build phases

Times in milliseconds. Clean editor and release builds ran once per configuration. Edit phases are medians. Independent compiler jobs overlap, so phase times cannot be added. Clean editor and release times are dominated by building godot-cpp and the bridge.

| Measurement | Demo before | Demo after | Expanded before | Expanded after |
| --- | ---: | ---: | ---: | ---: |
| Clean editor | 10,967 | 10,229 | 17,059 | 17,529 |
| Binding generation | 578 | 590 | 1,039 | 1,036 |
| godot-cpp | 7,354 | 6,767 | 12,159 | 12,538 |
| Bridge compilation | 2,860 | 2,698 | 3,668 | 3,766 |
| Edit script generation | 3 | 6 | 4 | 7 |
| Edit Spinel | 669 | 204 | 1,552 | 244 |
| Edit game C | 185 | 178 | 200 | 188 |
| Edit link | 51 | 53 | 52 | 52 |
| Release build | 9,318 | 9,565 | 17,046 | 18,166 |
| Release godot-cpp | 6,509 | 6,604 | 13,200 | 14,384 |
| Release Spinel | 676 | 214 | 1,679 | 291 |
| Release game C | 908 | 967 | 940 | 902 |

Expanded clean editor time rose by 470 ms in this run. Release builds also took 247 ms longer for demo and 1,120 ms longer for expanded. The expanded release spent an additional 1,184 ms in godot-cpp alone. These single observations do not establish a change in clean build performance.

### Memory and size

All values are bytes. Spinel peak RSS is the median of six gameplay compiler processes measured with macOS `/usr/bin/time -l`. Godot peak RSS is a separate headless 60 FPS platformer check, run once per case. Neither measurement includes the other process. Binary sizes refer to the individual dylibs.

| Measurement | Demo before | Demo after | Expanded before | Expanded after |
| --- | ---: | ---: | ---: | ---: |
| Ruby binding input | 209,088 | 27,511 | 504,515 | 42,750 |
| Spinel peak RSS | 83,394,560 | 41,623,552 | 152,977,408 | 44,253,184 |
| Godot peak RSS | 145,195,008 | 143,654,912 | 144,162,816 | 143,933,440 |
| Editor bridge | 1,561,168 | 1,561,168 | 2,410,560 | 2,410,560 |
| Editor game | 876,208 | 842,960 | 956,256 | 854,368 |
| Release bridge | 1,620,368 | 1,620,368 | 2,545,744 | 2,545,744 |
| Release game | 754,624 | 721,600 | 820,704 | 738,128 |

### Scaling with script count

Times are milliseconds after the change. RSS is the median peak for Spinel during a gameplay edit.

| Profile | Scripts | Edit median / p95 | Spinel | Game C | RSS MiB | Play median / p95 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| demo | 8 | 500 / 518 | 204 | 178 | 39.7 | 785 / 805 |
| demo | 40 | 763 / 793 | 348 | 296 | 48.5 | 1,071 / 1,092 |
| expanded | 8 | 552 / 597 | 244 | 188 | 42.2 | 795 / 849 |
| expanded | 40 | 861 / 880 | 411 | 319 | 49.8 | 1,147 / 1,206 |

Adding 32 scripts increased median edit time by 263 ms for demo and 309 ms for expanded. Spinel and native C compilation both grew. The expanded edit spent 411 ms in Spinel and 319 ms compiling the game C, against 244 and 188 ms with eight scripts. Restart medians stayed below 31 ms. The next place to measure is the generated gameplay code as script count grows.

### Coverage and correctness

| Profile | Classes | Methods | Properties | Signals |
| --- | ---: | ---: | ---: | ---: |
| Demo | 18 | 702 | 198 | 30 |
| Expanded | 93 | 1,643 | 535 | 54 |

Counts are unchanged. The compiler imports the existing integer getter pins. [Wrapper selection](../docs/architecture.md#binding-generation) keeps the public Ruby declarations, RBS and native ABI intact. These counts describe available declarations. The runtime checks exercise representative members.

The [regression suite](../README.md#run-the-tests) passed with a native display, including Inspector overrides, RBS, both optional families, 42 module swaps, 20 automatic reloads, failed and overlapping saves, signals, retained resources, streaming, 30/60/120 FPS gameplay and the native mouse check. Editor and CLI macOS exports passed failure recovery and relocated standalone execution for both profiles. The expanded export ran separately from the default suite. Script additions, renames, deletions and profile removal produced byte-identical generated Ruby, C, metadata and signatures after a clean rebuild and passed the same Godot assertions. Reload still replaces the scene. Live instance migration and Linux measurements remain open.
