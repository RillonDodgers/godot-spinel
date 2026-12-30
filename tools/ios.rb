require_relative "../build"
require_relative "project"

module IOS
  extend self
  ROOT = Pathname(__dir__).parent
  OUTPUT = ROOT / "build/ios"
  SDK = %w[xcrun --sdk iphoneos]
  TARGET = %w[-target arm64-apple-ios16.0]

  def stage(team, bundle)
    FileUtils.cp(%w[build.rb mise.toml .clang-format .rufo].map { ROOT / it }, ".", preserve: true)
    Project.copy_tree(ROOT / "src", "src")
    Project.copy_tree(ROOT / "examples/pulse", "demo", [".godot"])
    Dir.mkdir("demo/.godot")
    File.write("demo/.godot/extension_list.cfg", "res://pulse.gdextension\n")
    preset = Pathname("demo/export_presets.cfg")
    preset.write(preset.read.gsub("@TEAM@", team).gsub("@BUNDLE@", bundle))
    FileUtils.cp(ROOT / "demo/addons/godot_spinel/libspinel.dylib", "demo")
    Dir.mkdir("build")
    FileUtils.cp(ROOT / "build/extension_api.json", "build", preserve: true)
    # Never link cached Mac objects into the device archive.
    %w[cpp runtime].each { |name| Project.copy_tree(ROOT / "build" / name, "build/#{name}", %w[*.o *.a gen .active-profile .sconsign*]) }
  end

  def compile_archive
    Spinel.binding_metadata
    cpp = Spinel.build_cpp("ios", "arm64", true, "platform=ios", "ios_min_version=16.0")
    archive = "demo/libpulse.a"
    native = Spinel.apple_game("../#{archive}", "release")
    native.cc = [*SDK, "clang", *TARGET]
    native.cxx = [*SDK, "clang++", *TARGET, "-DSPINEL_STATIC_GAME"]
    Spinel.run("gmake", "-j6", "CC=" + native.cc.join(" "), "lib/libspinel_rt_pic.a", chdir: "build/runtime")
    bridge = Spinel.compile_bridge(cpp, true, native.cxx)
    Dir.chdir("build") do
      Spinel::ScriptGenerator.new("../demo", ".", "../src").main
      native.compile
      Spinel.run("xcrun", "libtool", "-static", "-o", "../#{archive}", "../#{bridge}", "../#{cpp}", *native.game_objects)
    end
  end

  def main
    team, bundle = ENV.values_at("IOS_TEAM", "IOS_BUNDLE")
    unless team&.match?(/\A[A-Z0-9]{10}\z/) && bundle&.match?(/\A[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+\z/)
      abort "Set IOS_TEAM and IOS_BUNDLE as described in docs/ios.md"
    end
    ENV["SPINEL_PROFILE"] = "pulse"
    OUTPUT.mkpath
    Dir.mktmpdir(nil, ROOT / "build") do |work|
      Dir.chdir(work) do
        stage(team, bundle)
        compile_archive
        Spinel.run("godot", "--headless", "--path", "demo", "--import")
        Spinel.run("godot", "--headless", "--path", "demo", "--export-release", "iOS", (OUTPUT / "Pulse.xcodeproj").to_s)
      end
    end
  end
end

IOS.main if $PROGRAM_NAME == __FILE__
