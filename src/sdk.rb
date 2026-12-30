require_relative "ruby/build_native"

module Spinel
  def command(*args)
    output, status = Open3.capture2e(*args)
    abort "#{args.join(" ")} failed: #{output}" unless status.success?
    output.strip
  rescue Errno::ENOENT
    abort "Missing #{args.first}. Install it and check the mise environment."
  end

  def build_project(project, sdk, cache, mode, mise)
    windows = Gem.win_platform?
    abort "Windows live reload is unavailable. Press Play to rebuild." if windows && mode == "watch"
    manifest = JSON.load_file("#{sdk}/manifest.json")
    platform = Platform.current
    abort "Install the #{platform.name} addon." unless manifest.fetch("platform") == platform.name
    abort "Expected Ruby #{manifest.fetch("ruby")}, got #{RUBY_VERSION}" unless RUBY_VERSION == manifest.fetch("ruby")
    version = manifest.fetch("spinel")
    compiler = command("spinel", "--version")
    abort "Expected spinel@#{version}, got #{compiler}" unless compiler.split[1] == version
    runtime = File.join(command(mise, "where", "spinel@#{version}").tr("\\", "/"), windows ? "lib" : "lib/spinel/lib")
    required = %w[spinel_rt.h libspinel_rt.a]
    required += %w[sp_gc.c win32/sys/mman.h] if windows
    required.each do |name|
      abort "Missing #{runtime}/#{name}. Reinstall spinel@#{version}." unless File.file?("#{runtime}/#{name}")
    end
    tools = platform.host == "macos" ? %w[cc c++] : %w[gcc g++]
    versions = tools.map { command(it, "--version").lines.first }
    key = Digest::SHA256.hexdigest(JSON.generate([manifest, versions, runtime, compiler]))
    FileUtils.mkdir_p(cache)
    Dir.chdir(cache) do
      File.open("build.lock", "w") do |lock|
        lock.flock(File::LOCK_EX)
        # Preserve the last good library even if rebuilding after an upgrade fails.
        unless File.exist?("cache.key") && File.read("cache.key") == key
          FileUtils.rm_f(%w[flags scripts.sha256 scripts.o runtime.o module_gc.o game-editor.o game-optimized.o linked-mode])
          File.write("cache.key", key)
        end
        sdk = Pathname(sdk).relative_path_from(Pathname.pwd).to_s
        project = Pathname(project).relative_path_from(Pathname.pwd).to_s
        native = "#{sdk}/native"
        archive = windows ? "#{runtime}/libspinel_rt.a" : "#{native}/libspinel_rt_pic.a"
        host = windows ? "#{native}/libspinel.dll.a" : "#{sdk}/../#{platform.bridge}"
        NativeBuild.new(project:, bindings: "#{sdk}/bindings", support: "#{sdk}/ruby", native:,
                        runtime:, archive:, host:, target: "libgame.#{platform.suffix}", mode:).main
      end
    end
  end
end

begin
  Spinel.timing = ARGV.delete("--timing")
  project = File.expand_path(ARGV.fetch(0))
  abort "Expected a Godot project" unless File.file?("#{project}/project.godot")
  Spinel.build_project(project, __dir__, "#{project}/.godot/spinel", ARGV.fetch(1, "editor"), ARGV.fetch(2, "mise"))
rescue ArgumentError, RuntimeError, SystemCallError => error
  abort error.message
end
