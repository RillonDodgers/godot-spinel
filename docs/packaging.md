# Windows addon packaging proposal

The first milestone is a ZIP someone can extract into an unrelated Godot 4.8 stable project on Windows x64. They enable Spinel Build, restart the editor once, attach a Ruby script, press F5, change a value and press F5 again. The second run must show the edit with the editor still open.

## What users install

- Godot 4.8 stable for Windows x64.
- mise and the [Spinel mise plugin](https://github.com/RillonDodgers/mise-spinel), added with `mise plugins install spinel https://github.com/RillonDodgers/mise-spinel.git`.
- MSYS2 with the UCRT64 packages listed in the plugin README.
- Ruby 4.1.0 and Spinel 2026.12.22.1, installed through mise before opening Godot.

The plugin builds the Spinel runtime locally and adds UCRT64 GCC to PATH under `mise exec`. Only maintainers need uv, SCons, Rufo and clang-format.

## How the current build works

- [The editor plugin](../demo/addons/godot_spinel/plugin.gd) invokes Ruby before Play. It also watches files during play. Those are independent operations.
- [The build driver](../build.rb) dumps the engine API, builds godot-cpp and prepares a binding profile. [The generator](../src/generate.rb) selects wrappers, reads project scripts and writes a dispatch table, Inspector metadata and a Ruby entry point.
- [The native builder](../src/build_native.rb) runs Spinel to generate C, compiles it and links the runtime. Windows currently combines gameplay and the language bridge in one DLL. Linux and macOS already load a separate gameplay library.
- [The bridge](../src/ruby.cpp) registers Ruby with Godot, exposes engine calls and forwards callbacks to gameplay. [GameAPI](../src/scripts.h) defines the interface. The editor can read script declarations without initializing the game.
- On Windows the editor loads a hidden copy named `~libspinel.dll`. A build can replace the original while the editor is open. A running game locks the original. Saving Ruby during play still triggers the watcher, which calls the unsupported Windows watch mode and reports a build error.

## Proposed package boundary

Start with the existing default 2D profile. Publish the supported classes and methods with each release. Changing the profile requires rebuilding the bridge and matching metadata together.

| Produced by maintainers | Produced locally for each project |
| --- | --- |
| Editor plugin, GDExtension descriptor, prebuilt bridge DLL and MinGW import library | Script inventory, Inspector values, selected wrappers and dispatch code |
| Binding index, reserved names, compiler RBS, public RBS and Ruby support code | Generated C, object files and gameplay DLL |
| Project build driver, native support sources and headers, version manifest, README and notices | Build lock, diagnostics and incremental cache |

Use the installed Spinel runtime. Keep godot-cpp, SCons, the full API dump, formatting tools and example scenes out of the consumer build. Ship no compiled project scripts.

Proposed ZIP contents

```text
addons/godot_spinel/
  plugin.cfg
  plugin.gd
  spinel.gdextension
  bin/windows-x86_64/libspinel.dll
  sdk/
    .gdignore
    manifest.json
    build.rb
    bindings/
    native/libspinel.dll.a
    ruby/
  README.md
  LICENSE
  THIRD_PARTY_NOTICES.md
```

Preserve Godot UID sidecars. Keep the descriptor visible to Godot. Use a package-specific descriptor and plugin configuration. Map only `windows.editor.x86_64` to `res://addons/godot_spinel/bin/windows-x86_64/libspinel.dll`. Set `compatibility_minimum` and `compatibility_maximum` to `4.8`. F5 uses the editor binary. Export templates have no matching library and may only show a warning. Omit the macOS export hook and explicitly report Windows exports as unsupported.

Put the import library in `sdk/native/libspinel.dll.a` under the addon. Keep disposable outputs in the project's `.godot/spinel/` directory, including `libgame.dll`.

The manifest pins Godot 4.8 stable, Spinel 2026.12.22.1, Ruby 4.1.0, the binding profile, the GameAPI version and a binding fingerprint. Record the release GCC version for diagnostics. Include the local GCC version and manifest in the cache key. A compiler update invalidates cached outputs and allows a fresh build.

## Implementation order

### 1. Prove the Windows DLL boundary

Keep the working build available while testing the split. Generate a MinGW import library from the bridge's existing `gs_*` exports. Export `spinel_game` with `__declspec(dllexport)` in [module.cpp](../src/module.cpp).

Import `gs_current_id` with `__declspec(dllimport)` and obtain its address at runtime. In a two-DLL test with UCRT64 GCC 16.2.0, the static table initializer still pointed to a local thunk with `dllimport` alone. A non-inlined helper returning the imported function address matched the bridge export at both `-O0` and `-O2`. Retain the identity check and repeat the test with the real bridge.

Add a Windows branch to `load_game` using `LoadLibraryExW` and `GetProcAddress`. Load gameplay by absolute path only in the game process. Loading it in the editor could pull in a second bridge alongside the hidden copy. Disable the Windows Play watcher and omit in-process reload paths.

Stage each successful build before replacing the gameplay DLL. The previous game may still be exiting when F5 starts a build. If the DLL is locked, rename it to a unique sibling and install the replacement. Restore the previous file on failure and clean up retired files once unlocked. A scratch test confirmed the old DLL remained callable after replacement. Test startup, shutdown, repeated F5 runs and F5 during play in Godot.

### 2. Separate release generation from project builds

Generate bindings and export validation rules once per profile. Ship script base classes and reserved names as data so project builds can skip the binding generator. Add the binding fingerprint to `GameAPI`, increment `GAME_ABI` and check both before gameplay initialization.

Pass project, SDK and cache roots explicitly. Replace demo-relative globs, generated requires, error links and plugin paths. Update the gameplay path and the “Run mise run build” diagnostic in `src/ruby.cpp`. Exclude addons and hidden directories. Handle empty projects without an existing gameplay DLL. Keep the repository tasks as development entry points.

Run the regression suite on macOS or Linux after the refactor. Its [project helper](../tools/project.rb) depends on symlinks and lacks a supported Windows setup.

### 3. Make setup predictable

Resolve mise from the GUI environment or a configured absolute path. Check both pinned tools are installed before invoking them. Set `MISE_EXEC_AUTO_INSTALL=0` for editor builds so F5 never starts a lengthy installation. Run from the packaged SDK directory with an explicit project root.

```text
mise exec ruby@4.1.0 spinel@2026.12.22.1 -- ruby build.rb
mise where spinel@2026.12.22.1
```

Use the versioned lookup for the runtime. Check the runtime files, GCC and G++ in the resolved environment. Name missing prerequisites in the editor. Avoid any dependency on the repository's `mise.toml`. Block Play on compilation failure and retain the previous good build.

### 4. Produce and test the ZIP

Add `package` and `test-package` mise tasks. Stage from an explicit file list, write version metadata and checksums, then extract into a temporary project outside this checkout. Test without access to the source checkout or dependency downloads. Verify the actual Ruby and Spinel versions with conflicting global mise defaults. Remove a pinned tool in an isolated test environment and confirm F5 reports it without installing anything.

Launch Godot from the desktop. Check Attach Script before and after the first restart. The restart requirement remains provisional until tested with the ZIP. Verify F5, including a second launch during play. Test paths with spaces and non-ASCII characters, a nested Ruby helper, an Inspector override, compiler error recovery and two projects with different scripts. Verify export warnings and run the platformer against the same package.

### 5. Publish a preview

Choose a public release location. Assets hosted only in the private repository require access. Establish licenses for this project and the Spinel mise plugin with their rights holders. Include notices for godot-cpp and the statically linked GCC runtime libraries. Publish the tested ZIP and checksum with a version tag. Add Godot Asset Store distribution after the installation test passes. Track Windows exports, live reload and additional operating systems separately.

## Release criteria

- A blank project opens with only the documented prerequisites and no missing-library errors. Ruby appears in Attach Script after one editor restart.
- Pressing F5 while the game is running builds and starts the new version. The bridge checksum stays constant.
- A missing tool gives an actionable message without triggering an install.
- Deleting the cache and upgrading the addon both allow a clean rebuild. No platformer resources or machine-specific paths are required.

## Distribution references

- [Godot plugin installation](https://docs.godotengine.org/en/stable/tutorials/plugins/editor/installing_plugins.html) covers ZIP installation and enabling editor plugins.
- [Godot Asset Store announcement](https://godotengine.org/article/introducing-the-godot-asset-store/) describes hosting and versioned downloads.
- [Lua GDExtension](https://github.com/gilzoide/lua-gdextension) provides a comparable language integration. Its [distribution repository](https://github.com/gilzoide/lua-gdextension-distribution) illustrates packaging the addon separately from development sources.
- [Luau GDExtension releases](https://github.com/fernforestgames/luau-gdextension/releases) illustrate platform-specific downloads.
