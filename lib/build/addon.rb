require_relative "../../src/build_native"

module Build
  class Addon
    ROOT = "demo/addons/godot_spinel"
    SDK = "#{ROOT}/sdk"

    def self.register
      path = "demo/.godot/extension_list.cfg"
      return if File.exist?(path)
      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, "res://addons/godot_spinel/spinel.gdextension\n")
    end

    def self.apple_directory(mode)
      mode == "release" ? "#{ROOT}/.export" : ROOT
    end

    def self.build_apple_game(mode)
      target = "../#{apple_directory(mode)}/libgame.dylib"
      Dir.chdir("build") { apple_game(target, mode).main }
    end

    def self.apple_game(target, mode)
      Spinel::NativeBuild.new(project: "../demo", bindings: ".", support: "../src", native: "../src",
                              runtime: "runtime/lib", archive: "runtime/lib/libspinel_rt_pic.a",
                              host: File.join(File.dirname(target), "libspinel.dylib"), target:, mode:)
    end
  end
end
