require_relative "src/build_native"
require_relative "src/prepare"

module Spinel
  CPP = "build/cpp"
  REVISION = "7d69bf214ce5f4bd2a75ce9047f606bdd536e679"
  ADDON = "demo/addons/godot_spinel"
  API = "build/extension_api.json"

  def run(*args, **options)
    system(*args, **options, exception: true)
  end

  def fetch_cpp
    unless File.exist?(CPP)
      Dir.mktmpdir(nil, "build") do |temp|
        source = File.join(temp, "cpp")
        Dir.mkdir(source)
        if ENV.fetch("PATH").split(File::PATH_SEPARATOR).any? { File.executable?(File.join(it, "gh")) }
          archive = File.join(temp, "cpp.tar.gz")
          run("gh", "api", "repos/godotengine/godot-cpp/tarball/#{REVISION}", out: archive)
          run("tar", "-xzf", archive, "--strip-components=1", "-C", source)
          File.write("#{source}/.revision", REVISION)
        else
          run("git", "init", "-q", source)
          run("git", "fetch", "--depth=1", "https://github.com/godotengine/godot-cpp.git", REVISION, chdir: source)
          run("git", "checkout", "-q", "--detach", "FETCH_HEAD", chdir: source)
        end
        File.rename(source, CPP)
      end
    end
    actual = if File.exist?("#{CPP}/.git")
        Open3.capture2("git", "rev-parse", "HEAD", chdir: CPP).first.strip
      else
        File.read("#{CPP}/.revision").strip
      end
    abort "Expected godot-cpp #{REVISION} in #{CPP}" unless actual == REVISION
  end

  def build_cpp(host, arch, release, *options)
    fetch_cpp
    options << "use_mingw=yes" if host == "windows"
    target = release ? "template_release" : "template_debug"
    archive = "#{CPP}/bin/libgodot-cpp.#{host}.#{target}.#{arch}.a"
    # Debug and release share generated headers.
    active = "#{CPP}/.active-profile"
    stamps = [archive + ".profile", active]
    selection = File.expand_path("build/profile.json")
    unless File.exist?(archive) && stamps.all? { File.exist?(it) && FileUtils.compare_file(it, selection) }
      FileUtils.rm_f(active)
      run("mise", "x", "uv@0.14.0", "--", "uvx", "--from", "scons==4.11.1", "scons", "-j8", *options,
      "arch=#{arch}", "api_version=4.8", "build_profile=#{selection}", "target=#{target}", chdir: CPP)
      stamps.each { FileUtils.cp(selection, it) }
    end
    archive
  end

  def build_runtime(host)
    return if File.exist?(PIC)
    downloads = File.expand_path("~/Downloads/spinel-2026.12.22.1")
    source = ENV["SPINEL_SRC"]
    source = File.directory?(downloads) ? downloads : "../spinel" if source.to_s.empty?
    abort "Set SPINEL_SRC to the Spinel 2026.12.22.1 source directory." unless File.file?("#{source}/Makefile")
    runtime = "build/runtime"
    FileUtils.mkdir_p(runtime)
    run("cp", "-a", *%w[Makefile mk lib tools src].map { File.join(source, it) }, *Dir["#{source}/*.mk"], runtime)
    run(host == "macos" ? "gmake" : "make", "-j4", "lib/libspinel_rt_pic.a", chdir: runtime)
  end

  def clean
    # Preserve SDKs, measurements and exported apps.
    FileUtils.rm_rf(["demo/.godot/spinel", "#{ADDON}/sdk", "#{ADDON}/bin"])
    FileUtils.rm_f("build/libspinel.dll.a")
    FileUtils.rm_f(BINDING_OUTPUTS)
    FileUtils.rm_f(%w[extension_api.json coverage.txt scripts.inc export_rules.inc
                      entry.rb compiled.rb scripts.sha256 ruby-sources.sha256 flags cflags game.h game.c game.pch spinel/game.c spinel/game.h
                      ruby.o ruby-release.o scripts.o runtime.o module_gc.o game-editor.o game-optimized.o
                      linked-mode export-linked-mode].map { "build/#{it}" })
    ["build", ADDON, "#{ADDON}/.export"].each do |path|
      FileUtils.rm_f(Dir["#{path}/{libspinel,libgame}.{so,dylib,dll}"])
    end
  end

  def build(mode)
    return clean if mode == "clean"
    if mode == "package"
      abort "Package the demo binding profile only" unless profile == "demo"
      abort "Package on Windows or Linux x86_64" if RUBY_PLATFORM.include?("darwin")
    end
    profile
    if !File.size?(API) || File.mtime("mise.toml") > File.mtime(API)
      run("mise", "exec", "--", "godot", "--headless", "--dump-extension-api", chdir: "build")
    end
    if mode == "coverage"
      require_relative "src/api_coverage"
      summary, report = coverage(JSON.load_file(API))
      update("build/coverage.txt", report)
      puts summary, "Full report in build/coverage.txt"
      return
    end
    arch = RbConfig::CONFIG["host_cpu"]
    release = mode == "release"
    if RUBY_PLATFORM.include?("darwin") && arch == "arm64"
      host, library = "macos", "libgame.dylib"
    elsif Gem.win_platform? && arch == "x64" && !release
      abort "Windows live reload is unavailable. Press Play to rebuild." if mode == "watch"
      host, arch, library = "windows", "x86_64", "libgame.dll"
    elsif RUBY_PLATFORM.include?("linux") && arch == "x86_64" && !release
      host, library = "linux", "libgame.so"
    else
      abort "Unsupported host for #{mode}: #{RUBY_PLATFORM}"
    end
    started = clock
    binding_metadata
    elapsed("Bindings", started)
    started = clock
    archive = build_cpp(host, arch, release)
    elapsed("godot-cpp", started)
    build_runtime(host) unless host == "windows"
    extensions = "demo/.godot/extension_list.cfg"
    unless File.exist?(extensions)
      FileUtils.mkdir_p(File.dirname(extensions))
      File.write(extensions, "res://addons/godot_spinel/spinel.gdextension\n")
    end
    if host == "macos"
      directory = release ? "#{ADDON}/.export" : ADDON
      FileUtils.mkdir_p(directory)
      build_bridge(archive, host, "#{directory}/libspinel.dylib", mode)
      Dir.chdir("build") { apple_game("../#{directory}/#{library}", mode).main }
    else
      directory = "#{ADDON}/bin/#{host}-#{arch}"
      FileUtils.mkdir_p(directory)
      build_bridge(archive, host, "#{directory}/libspinel#{File.extname(library)}", mode)
      sdk = "#{ADDON}/sdk"
      install_sdk(host, sdk)
      if mode == "package"
        require_relative "tools/package"
        return package(host)
      end
      args = [RbConfig.ruby, "#{sdk}/build.rb", File.expand_path("demo"), mode]
      args << "--timing" if timing
      system(*args) || exit($?.exitstatus || 1)
    end
  end

  def main(args)
    modes = %w[optimized editor watch release coverage package clean]
    self.timing = args.delete("--timing")
    if args.intersect?(%w[-h --help])
      puts "Usage: ruby build.rb [#{modes.join("|")}] [--timing]"
      return
    end
    mode = args.first || "optimized"
    unless args.size <= 1 && modes.include?(mode)
      warn "invalid choice: #{args.join(" ")} (choose from #{modes.join(", ")})"
      exit 2
    end
    Dir.chdir(__dir__) do
      FileUtils.mkdir_p("build")
      File.open("build/build.lock", "w") do |lock|
        lock.flock(File::LOCK_EX)
        build(mode)
      end
    end
  rescue ArgumentError, RuntimeError => error
    abort error.message
  end
end

Spinel.main(ARGV) if $PROGRAM_NAME == __FILE__
