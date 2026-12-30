# Editor addon packaging

[Installation guide](addon.md) · [GitHub Releases](https://github.com/RillonDodgers/godot-spinel/releases) · [Build architecture](architecture.md)

The alpha targets Godot 4.8 stable with Ruby 4.1.0 and Spinel 2026.12.22.1. Each ZIP contains a single host bridge. All three packages support editor Play. Export templates have no matching library. Spinel Build emits an explicit warning during export.

| Host | Bridge under `addons/godot_spinel/bin/` | Gameplay in `.godot/spinel/` | Save during Play |
| --- | --- | --- | --- |
| Windows x86_64 | `windows-x86_64/libspinel.dll` | `libgame.dll` | Press F5 again |
| Linux x86_64 | `linux-x86_64/libspinel.so` | `libgame.so` | Debugger scene restart |
| macOS arm64 | `macos-arm64/libspinel.dylib` | `libgame.dylib` | Debugger scene restart |

## 1. Native boundary

Godot loads the bridge and registers Ruby in the editor. The game process alone loads gameplay. On Windows, [the loader](../src/ruby.cpp) uses an absolute path with `LoadLibraryExW` and looks up `spinel_game`. MinGW can use a local thunk in a static initializer even with `dllimport`. [The module](../src/module.cpp) obtains the address of `gs_current_id` from a non-inlined helper. The bridge checks that address, GameAPI version 3 and the binding fingerprint before initialization.

The [native builder](../src/build_native.rb) stages each link. On Windows it retires the previous DLL under a unique sibling name, restores it if installation fails and retries removal after the old process exits. Godot can enable processing after `_enter_tree`. The plugin defers disabling the Windows watcher and guards the callback directly. A running game keeps its loaded code until F5 starts another process.

## 2. Maintainer and project builds

Run the [source build prerequisites](../README.md#first-build-on-apple-silicon-or-linux-x86-64) or [Windows setup](../README.md#run-the-demo-on-windows-x64) on each native host. Use separate checkouts, dependency installations and caches. On WSL keep the Linux checkout under the Linux home directory. Only the final ZIPs and checksums are portable release files.

[Binding generation](../lib/build/bindings.rb) prepares the default 2D profile and export rules for the [native bridge](../lib/build/bridge.rb). Changing the profile requires matching bridge and metadata. The [packager](../lib/build/packaging.rb) stages an explicit list under `addons/godot_spinel/`.

- `plugin.gd`, `plugin.cfg` and `spinel.gdextension` include both UID sidecars. The descriptor selects one editor architecture and bounds compatibility to 4.8.
- `sdk/.gdignore` hides the driver, manifest, native inputs, Ruby support and bindings from Godot. The descriptor remains visible.
- `sdk/bindings/` includes the wrapper index, reserved names by script base, fingerprint header, compiler RBS and public RBS. The public RBS lists the supported classes and methods.
- `sdk/native/` includes gameplay sources and headers. Windows uses the installed Spinel runtime and `libspinel.dll.a`. Unix builds use installed headers. Spinel's Unix `make install` omits both `libspinel_rt_pic.a` and `sp_gc.c`, so maintainers build and include the PIC archive and collector object from the pinned source. This keeps the full source tree and make out of F5.
- `README.md`, `LICENSE` and `THIRD_PARTY_NOTICES.md` travel with the addon. Windows packaging appends the MSYS2 GCC and runtime notices.

The SDK contains no project scripts, godot-cpp checkout, full API dump, SCons or formatters. It scans the explicit project root, skipping hidden directories and top-level addons. Windows and Linux use this SDK in the repository demo. The Mac development plugin retains its source-based export path and sibling dylibs. The Mac ZIP uses a separate bridge with a cache-relative install name and omits the export implementation.

## 3. Editor setup and cache

[Spinel Build](../demo/addons/godot_spinel/plugin.gd) resolves mise on PATH or via **Editor Settings → Spinel → Build → Mise Path**. It checks both versions with `mise where` and runs from the SDK directory with offline mode and automatic installation disabled. To diagnose a build, run the following in the installed `sdk/` directory with the project path substituted.

```sh
mise where ruby@4.1.0
mise where spinel@2026.12.22.1
mise exec ruby@4.1.0 spinel@2026.12.22.1 -- ruby build.rb "/absolute/path/to/project" editor
```

The [SDK driver](../src/sdk.rb) verifies the running Ruby, compiler version, runtime files and C/C++ compilers. The manifest records the platform, version pins, profile, ABI, fingerprint, SDK digest and release compiler. The project cache key includes the manifest, local compilers and runtime location. A changed key invalidates intermediate files while preserving the last good library. A failed build blocks Play. The project lock, generated entry, wrappers, script table, generated C and compiled objects stay in the disposable cache.

## 4. Verify an installation

Install Minitest with `mise exec -- gem install minitest` if needed. Run `mise run test-package` to build the native ZIP and checksum and run [the installation tests](../tests/integration/test_package_installation.rb) in temporary projects. Release CI runs `mise exec -- ruby tests/package.rb` directly to check the exact ZIP it will upload. Windows requires system tar. Unix requires zip and unzip. The separate `mise run test` suite uses Unix symlinks and checks optional profiles, generated signatures, gameplay, swapping and reload.

The package checks cover a blank project, the Attach Script language selector before and after reopening, offline pins with conflicting defaults, a missing tool in an isolated data directory, a Unicode project path with spaces, nested helpers, Inspector overrides, two Play sessions, failure recovery, upgrade and cache deletion, export warnings and the platformer. The bridge hash must stay fixed. Godot 4.8 offered Ruby on first launch in the clean Windows and Linux tests. If an already open project has not discovered the extension, allow one editor restart.

For a desktop release check, extract into an unrelated project, enable Spinel Build, attach a Ruby script, press F5, edit a value and press F5 during play. Verify the new value and unchanged bridge hash. Test from a desktop session without a developer shell. On Apple hardware also verify the downloaded ZIP with Gatekeeper, test scene reload and check the development export with the macOS template. Signing and notarization of distributed binaries and iOS device validation are separate checks.

## 5. Release

Set `Build::SDK::VERSION` in [sdk.rb](../lib/build/sdk.rb) to the SemVer version, such as `1.0.0-alpha.1`. Commit the change and tag that commit with the matching annotated tag, such as `v1.0.0-alpha.1`. Give each new alpha its own number and tag.

Pushing the tag starts the [release workflow](../.github/workflows/release.yml). It builds on native Windows, Ubuntu and Apple Silicon runners. Each runner exercises its own extracted ZIP. Only after all three pass does the publishing job verify the three checksums and attach all six files to the public GitHub release. A hyphenated version creates a prerelease. Keep ordinary commits and branches free of release triggers.

For a Godot Asset Store submission use the tested version, the installation guide and the MIT and third-party notices. Confirm the publisher account and review the store's package requirements before submitting. Track standalone exports, Windows live reload and additional architectures [separately](roadmap.md#later-work).

## Distribution references

- [Godot plugin installation](https://docs.godotengine.org/en/stable/tutorials/plugins/editor/installing_plugins.html) covers ZIP installation and enabling editor plugins.
- [Godot Asset Store announcement](https://godotengine.org/article/introducing-the-godot-asset-store/) describes hosting and versioned downloads.
- [Lua GDExtension](https://github.com/gilzoide/lua-gdextension) provides a comparable language integration. Its [distribution repository](https://github.com/gilzoide/lua-gdextension-distribution) illustrates packaging the addon separately from development sources.
- [Luau GDExtension releases](https://github.com/fernforestgames/luau-gdextension/releases) illustrate platform-specific downloads.
