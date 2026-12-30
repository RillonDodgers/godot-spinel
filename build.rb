require_relative "lib/build/addon"
require_relative "lib/build/bindings"
require_relative "lib/build/bridge"
require_relative "lib/build/cleaner"
require_relative "lib/build/cli"
require_relative "lib/build/godot_api"
require_relative "lib/build/godot_cpp"
require_relative "lib/build/packaging"
require_relative "lib/build/runtime"
require_relative "lib/build/sdk"

module Build
  def self.build(mode)
    Driver.new(mode).build
  end

  class Driver
    def initialize(mode)
      @mode = mode
    end

    def build
      return Cleaner.clean if @mode == "clean"
      abort "Package the demo binding profile only" if Spinel.profile != "demo" && @mode == "package"

      GodotAPI.prepare
      return GodotAPI.report_coverage if @mode == "coverage"

      @platform = Spinel::Platform.current
      validate_platform
      timed("Bindings") { Bindings.generate }
      build_bridge
      build_game_or_package
    end

    private

    def validate_platform
      if @mode == "release" && @platform.host != "macos"
        abort "Standalone exports require Apple Silicon"
      end
      if @mode == "watch" && @platform.host == "windows"
        abort "Windows live reload is unavailable. Press Play to rebuild."
      end
    end

    def build_bridge
      archive = timed("godot-cpp") do
        GodotCpp.build(@platform.host, @platform.arch, release: @mode == "release")
      end
      Runtime.build(@platform.host) unless @platform.host == "windows"
      Addon.register
      Bridge.new(@platform, @mode).build(archive)
    end

    def build_game_or_package
      return Addon.build_apple_game(@mode) if @platform.host == "macos" && @mode != "package"

      SDK.install(@platform)
      return Packaging.new(@platform).create_zip if @mode == "package"
      SDK.build_game(@mode)
    end

    def timed(label)
      started = Spinel.clock
      result = yield
      Spinel.elapsed(label, started)
      result
    end
  end
  private_constant :Driver
end

Build::CLI.run(ARGV, root: __dir__) { |mode| Build.build(mode) } if $PROGRAM_NAME == __FILE__
