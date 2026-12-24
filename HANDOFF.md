# Next milestone — automatic Godot binding discovery

Read [PROJECT_CONTEXT.md](PROJECT_CONTEXT.md) and [README.md](README.md), then inspect the current implementation.

The goal is to write Godot games in Ruby with a C#-style editor workflow and ahead-of-time native compilation. We use Godot 4.8, official godot-cpp bindings and Spinel. The counter and movement demos already work on Linux.

## What to build

Replace the per-member `METHODS` and `PROPERTIES` lists in `src/bindings.py` with automatic discovery from Godot's `extension_api.json`. Start with Node2D. Keep the choice of classes separate from the rules for selecting their members.

- Centralize type support and conversion rules. Start with float and Vector2 arguments and results, plus void returns. Adding a type should unlock compatible methods and properties automatically.
- Generate Ruby methods, property accessors, Spinel FFI declarations and typed godot-cpp wrappers from the same validated signatures.
- Skip unsupported signatures and write a deterministic report under `build/` explaining each exclusion. Keep unexpected generator failures visible.
- Preserve inheritance, native object lifetime checks, Vector2 copy semantics and incremental builds. Avoid duplicate accessors and collisions with handwritten Ruby helpers.

## How to verify it

Show that `global_translate` and `rotation_degrees` work in compiled Ruby without adding their names to a generator allowlist. Add generator tests and a headless Ruby test that checks the resulting motion and rotation. Preserve both existing demos and test that an unchanged rebuild does no unnecessary work.

```sh
./build.sh
mise exec -- godot --headless --path demo --script check.rb
for fps in 30 120; do
    mise exec -- godot --headless --path demo --script check_motion.rb --fixed-fps "$fps" || exit 1
done
```

Update PROJECT_CONTEXT.md with coverage, exclusions and test results. Leave changes uncommitted for review.

## Moving to macOS

The commands above currently target Linux x86-64. On a Mac, first establish a native build and run the existing tests before changing discovery. Check the godot-cpp archive name, compiler and linker flags, shell dependencies, and the macOS library entry in `demo/addons/godot_spinel/spinel.gdextension`. Keep Linux working.

Use the mise-managed Godot version and a matching local Spinel 2026.12.22.1 source release. Set `SPINEL_SRC` if it lives outside `~/Downloads/spinel-2026.12.22.1`. Reuse existing source where available. The repository excludes downloaded dependencies, generated files and native binaries.
