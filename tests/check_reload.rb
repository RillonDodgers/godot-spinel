require_relative "support"
include Checks

temporary_project do |root|
  project = copy_project(root, fixtures: true)
  addon = project / "addons/godot_spinel"
  mac = RUBY_PLATFORM.include?("darwin")
  library = addon / (mac ? "libgame.dylib" : "libgame.so")
  host = addon / ("libspinel" + library.extname)
  build(root, "Original platformer")
  stamp = host.mtime
  FileUtils.cp(library, addon / ".original")
  player = project / "platform_player.rb"
  original = player.read
  player.write(original.gsub("* speed", "* speed * 2.0").gsub("360.0", "400.0"))
  build(root, "Changed movement and default speed")
  assert(host.mtime == stamp)
  library.rename(addon / ".changed")
  player.write(original)
  FileUtils.cp(addon / ".original", library)

  # A valid dynamic library with an incompatible API must never be activated.
  source = root / "invalid.cpp"
  source.write(<<~CPP)
    #include "scripts.h"
    extern "C" const GameAPI *spinel_game() {
        static const GameAPI bad = {GAME_ABI + 1};
        return &bad;
    }
  CPP
  system("cc", mac ? "-dynamiclib" : "-shared", "-fPIC", "-std=c++17", "-Isrc", source.to_s, "-o", (addon / ".invalid").to_s, exception: true)
  system("mise", "exec", "--", "godot", "--headless", "--path", project.to_s, "--import", exception: true)
  run(project, "--script", File.expand_path("tests/reload/swap.gd"))
  assert(addon.glob(".spinel-*").empty?)
end
