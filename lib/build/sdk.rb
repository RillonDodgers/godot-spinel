require_relative "runtime"
require_relative "addon"
require_relative "../../src/selection"

module Build
  class SDK
    VERSION = "1.0.0-alpha.1"

    def self.install(platform)
      new(platform).install
    end

    def self.build_game(mode)
      args = [RbConfig.ruby, "#{Addon::SDK}/build.rb", File.expand_path("demo"), mode]
      args << "--timing" if Spinel.timing
      system(*args) || exit($?.exitstatus || 1)
    end

    # The manifest hashes these files in insertion order.
    def self.files(host)
      files = { "build.rb" => "src/sdk.rb" }
      %w[build_native.rb generate.rb runtime_source.rb variants.rb exports.rb game.rb].each { files["ruby/#{it}"] = "src/#{it}" }
      %w[bindings.rbs spinel.rbs wrappers.json binding-names.json fingerprint.h].each do |name|
        files["bindings/#{name}"] = "build/#{name}"
      end
      %w[module.cpp scripts.h runtime.c game.map].each { files["native/#{it}"] = "src/#{it}" }
      if host == "windows"
        files["native/libspinel.dll.a"] = "build/libspinel.dll.a"
        files["native/module_gc.c"] = "src/module_gc.c"
      else
        files["native/libspinel_rt_pic.a"] = Runtime::PIC
        files["native/module_gc.o"] = "build/module_gc.o"
      end
      files
    end

    def initialize(platform)
      @platform = platform
      @files = self.class.files(platform.host)
    end

    def install
      compile_collector unless @platform.host == "windows"
      FileUtils.mkdir_p(Addon::SDK)
      Spinel.update("#{Addon::SDK}/.gdignore", "")
      copy_files
      Spinel.update("#{Addon::SDK}/manifest.json", JSON.pretty_generate(manifest) + "\n")
    end

    private

    def compile_collector
      # Upstream make install omits sp_gc.c and the PIC archive.
      flags = %w[cc -O2 -ffp-contract=off -fPIC -Ibuild/runtime/lib
                 -Ibuild/runtime/lib/regexp -Ibuild/runtime/lib/regexp/shim]
      Spinel::CompileUnit.collector("build/module_gc.o", "src/module_gc.c", flags, "build/runtime/lib", Runtime::PIC).compile
    end

    def copy_files
      @files.each do |name, source|
        dest = "#{Addon::SDK}/#{name}"
        FileUtils.mkdir_p(File.dirname(dest))
        FileUtils.cp(source, dest) unless File.file?(dest) && FileUtils.compare_file(source, dest)
      end
    end

    def manifest
      {
        version: VERSION,
        platform: @platform.name,
        godot: "4.8-stable",
        ruby: "4.1.0",
        spinel: "2026.12.22.1",
        profile: Spinel.profile,
        game_abi: Integer(File.read("src/scripts.h")[/GAME_ABI = (\d+)/, 1]),
        fingerprint: File.read("build/fingerprint.h")[/[a-f0-9]{64}/],
        compiler: compiler_version,
        sdk: sdk_digest,
      }
    end

    def compiler_version
      compiler = @platform.host == "macos" ? "cc" : "gcc"
      Command.output(compiler, "--version").lines.first.strip
    end

    def sdk_digest
      digest = Digest::SHA256.new
      @files.each_value { |source| digest << Digest::SHA256.file(source).hexdigest }
      digest.hexdigest
    end
  end
end
