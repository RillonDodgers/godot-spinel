require_relative "../lib/build/addon"
require_relative "../lib/build/bindings"
require_relative "../lib/build/bridge"
require_relative "../lib/build/godot_cpp"
require_relative "../lib/project"

module IOS
  extend self
  ROOT = Pathname(__dir__).parent
  OUTPUT = ROOT / "build/ios"
  SDK = %w[xcrun --sdk iphoneos]
  TARGET = %w[-target arm64-apple-ios16.0]

  def stage(team, bundle)
    Project.stage_build(Pathname.pwd, source: ROOT)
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
    Build::Bindings.generate
    cpp = Build::GodotCpp.build("ios", "arm64", release: true, options: %w[platform=ios ios_min_version=16.0])
    archive = "demo/libpulse.a"
    native = Build::Addon.apple_game("../#{archive}", "release")
    native.cc = [*SDK, "clang", *TARGET]
    native.cxx = [*SDK, "clang++", *TARGET, "-DSPINEL_STATIC_GAME"]
    Command.run("gmake", "-j6", "CC=" + native.cc.join(" "), "lib/libspinel_rt_pic.a", chdir: "build/runtime")
    bridge = Build::Bridge.compile(cpp, host: "ios", mode: "release", compiler: native.cxx)
    Dir.chdir("build") do
      Spinel::ScriptGenerator.new("../demo", ".", "../src").main
      native.compile
      Command.run("xcrun", "libtool", "-static", "-o", "../#{archive}", "../#{bridge}", "../#{cpp}", *native.game_objects)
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
        Command.run("godot", "--headless", "--path", "demo", "--import")
        Command.run("godot", "--headless", "--path", "demo", "--export-release", "iOS", (OUTPUT / "Pulse.xcodeproj").to_s)
      end
    end
  end
end

IOS.main if $PROGRAM_NAME == __FILE__
