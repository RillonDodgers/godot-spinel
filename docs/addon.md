# Spinel Build alpha

Use **Godot 4.8 stable** and the ZIP matching your Windows x86_64, Linux x86_64 or macOS arm64 editor. This alpha supports Play (F5). Packaged exports are unsupported. The Ruby API may change between alpha releases.

## Install

1. Install [mise](https://mise.jdx.dev/) and the [Spinel plugin prerequisites](https://github.com/RillonDodgers/mise-spinel#readme), including a recent authenticated GitHub CLI. Windows needs MSYS2 UCRT64 with GCC and G++. Apple Silicon needs Xcode Command Line Tools. Linux needs GCC, G++, GNU make and development headers. The Linux bridge requires glibc 2.34 and libstdc++ with GLIBCXX_3.4.29 or newer.
2. Run these commands before opening Godot.

   ```sh
   mise plugins install spinel https://github.com/RillonDodgers/mise-spinel.git
   mise install ruby@4.1.0
   mise exec ruby@4.1.0 -- mise install spinel@2026.12.22.1
   ```

3. Extract into the folder containing `project.godot`. Keep `addons/godot_spinel` intact. Enable **Spinel Build** in **Project Settings → Plugins**. Restart the editor once if Ruby is missing from Attach Script.
4. If the desktop cannot find mise, configure the absolute executable path under **Editor Settings → Spinel → Build → Mise Path**. A custom MSYS2 installation also needs `SPINEL_MSYS2_ROOT` in the editor environment.

## First script

Attach a Ruby script named `player.rb` to a Node2D. Save the scene as your main scene. Use one distinct Godot subclass per attached file.

```ruby
class Player < Godot::Node2D
  export :speed, default: 120.0

  def _ready
    puts speed
  end
end
```

Press F5, change the speed and press F5 again. An Inspector override takes precedence over the default. Windows rebuilds on Play. Linux and macOS can also restart the running scene on save with the debugger attached. A failed build leaves the previous gameplay library intact. See **Spinel Build** for diagnostics.

See [bindings.rbs](sdk/bindings/bindings.rbs) for methods and the `reserved` keys in [binding-names.json](sdk/bindings/binding-names.json) for script bases. Use literal `require_relative` paths for helpers. Keep scripts outside `addons/` and hidden directories.

To upgrade, close the editor and replace the addon folder. The next Play rebuilds as needed. You can delete `.godot/spinel/` with the editor and game closed. Keep this cache out of source control. The SDK uses the installed compiler and headers. Each Unix ZIP also supplies a matching position-independent runtime and collector object.
