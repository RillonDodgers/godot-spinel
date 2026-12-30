require "tmpdir"
require_relative "generate"

module Spinel
  def clock
    Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end

  attr_accessor :timing

  def elapsed(label, started)
    warn format("%-20s %7.1f ms", label, (clock - started) * 1000) if timing
  end

  def stale?(output, *inputs)
    return true unless File.exist?(output)
    stamp = File.mtime(output)
    inputs.any? { File.mtime(it) >= stamp }
  end

  class CompileUnit
    def initialize(output, source, args, *dependencies)
      @output, @source, @args, @dependencies = output, source, args, dependencies
    end

    def needs_build?
      Spinel.stale?(@output, @source, *@dependencies, *NativeBuild::TOOLS)
    end

    def compile
      return unless needs_build?
      started = Spinel.clock
      temp = @output + ".tmp"
      system(*@args, "-c", @source, "-o", temp, exception: true)
      File.rename(temp, @output)
      Spinel.elapsed(File.basename(@output), started)
    end
  end

  class NativeBuild
    WINDOWS = Gem.win_platform?
    RUNTIME = WINDOWS ? File.join(`mise where spinel`.strip.tr("\\", "/"), "lib") : "build/runtime/lib"
    RUNTIME_ARCHIVE = File.join(RUNTIME, WINDOWS ? "libspinel_rt.a" : "libspinel_rt_pic.a")
    BRIDGE_FLAGS = %w[-std=c++17 -O2 -fPIC -fvisibility=hidden -Ibuild/cpp/gen/include -Ibuild/cpp/include -Ibuild/cpp/gdextension -Ibuild]
    TOOLS = ["build.rb", __FILE__]
    attr_accessor :cc, :cxx
    attr_reader :bridge

    def initialize(archive, target, mode)
      @cc, @cxx = WINDOWS ? [["gcc", "-I#{RUNTIME}/win32"], ["g++"]] : [["cc"], ["c++"]]
      @archive, @target = archive, target
      @host = File.join(File.dirname(target), "libspinel" + File.extname(target))
      @editor = %w[editor watch].include?(mode)
      @exporting = mode == "release"
      @watch = mode == "watch"
      @mac = RUBY_PLATFORM.include?("darwin")
      @mode = @editor ? "editor" : "optimized"
      @last_mode = @exporting ? "build/export-linked-mode" : "build/linked-mode"
      @game = "build/game-#{@mode}.o"
      @bridge = @exporting ? "build/ruby-release.o" : "build/ruby.o"
      @scripts, @runtime, @collector = %w[build/scripts.o build/runtime.o build/module_gc.o]
    end

    def main(generator)
      @initial = revision
      started = Spinel.clock
      generator.main
      Spinel.elapsed("Generation", started)
      compile
      link
      puts "SPINEL_GAME " + Digest::SHA256.file(@target).hexdigest if @watch
      Spinel.elapsed("Native build total", started)
    ensure
      check_revision
    end

    def revision
      Spinel.ruby_files.to_h { [it, File.ctime(it)] }
    rescue Errno::ENOENT
      nil
    end

    def check_revision
      return if @initial && revision == @initial
      # A retry must run Spinel even if the edit was reverted.
      FileUtils.rm_f("build/flags")
      exit 75 if @watch
      abort "Ruby sources changed during build. Retry."
    end

    def compile
      jobs = native_units.select(&:needs_build?).map do |unit|
        Thread.new { unit.compile }
      end
      compile_gameplay
    ensure
      # Wait for every compiler before releasing the build lock.
      errors = jobs&.filter_map do |job|
        job.value
        nil
      rescue StandardError => error
        error
      end
      raise errors.first if errors&.any?
    end

    def native_units
      defines = @exporting ? %w[-DSPINEL_STANDALONE] : %w[-DDEBUG_ENABLED -DDEBUG_METHODS_ENABLED]
      defines << "-DSPINEL_STANDALONE" if WINDOWS
      [
        CompileUnit.new(@collector, "src/module_gc.c", cc + %W[-O2 -ffp-contract=off -fPIC -I#{RUNTIME} -I#{RUNTIME}/regexp -I#{RUNTIME}/regexp/shim], "#{RUNTIME}/sp_gc.c", RUNTIME_ARCHIVE),
        CompileUnit.new(bridge, "src/ruby.cpp", cxx + BRIDGE_FLAGS + defines, "src/scripts.h", "build/fingerprint.h", "build/bindings.inc", "build/export_rules.inc", @archive),
        CompileUnit.new(@scripts, "src/module.cpp", cxx + %w[-std=c++17 -Ibuild -fPIC -fvisibility=hidden], "build/scripts.inc", "build/fingerprint.h", "src/scripts.h"),
      ]
    end

    def compile_gameplay
      flags = [*cc, "-fPIC", *spinel, "-Ibuild", "-I#{RUNTIME}", "-I#{RUNTIME}/regexp", "-Wno-comment", "-Wno-unused-value"]
      deps = ["build/cflags", RUNTIME_ARCHIVE]
      CompileUnit.new(@runtime, "src/runtime.c", [*flags, "-O2"], "build/game.h", *deps).compile
      flags << (@editor ? "-O0" : "-O2")
      flags << "-Wno-parentheses-equality" if @mac
      if @editor && @mac
        pch = "build/game.pch"
        flags << "-DSPINEL_EXT_KERNEL=1"
        CompileUnit.new(pch, "#{RUNTIME}/spinel_rt.h", [*flags, "-x", "c-header"], *deps).compile
        flags.push("-include-pch", pch)
        deps << pch
      end
      CompileUnit.new(@game, "build/game.c", flags, *deps).compile
    end

    def spinel
      flags = "build/flags"
      inputs = %w[build/entry.rb build/ruby-sources.sha256 src/game.rb build/compiled.rb build/spinel.rbs] + TOOLS
      if Spinel.stale?(flags, *inputs) || !%w[build/game.h build/game.c].all? { File.exist?(it) }
        started = Spinel.clock
        FileUtils.mkdir_p("build/spinel")
        output, status = Open3.capture2(*%w[spinel build/entry.rb --rbs build/spinel.rbs -c -o build/spinel/game.c --ext-init game_init --ext-entry Game.dispatch --print-build])
        exit(status.exitstatus || 1) unless status.success?
        %w[game.c game.h].each { Spinel.update("build/#{it}", File.read("build/spinel/#{it}")) }
        File.write(flags, output)
        Spinel.elapsed("Spinel", started)
      end
      options = File.readlines(flags).grep(/\A(cflag|define) /).map { it.split[1] }
      Spinel.update("build/cflags", options.join("\n"))
      options
    end

    def game_objects
      [@scripts, @runtime, @collector, @game, RUNTIME_ARCHIVE]
    end

    def linker
      @mac ? %w[c++ -dynamiclib] : %w[c++ -shared -Wl,-z,defs]
    end

    def link
      retired = @target + ".retired-"
      Dir.glob(retired + "*").each { FileUtils.rm_f(it) } if WINDOWS
      rebuild_host = Spinel.stale?(@host, bridge, @archive) || (WINDOWS && !File.exist?("build/libspinel.dll.a"))
      if @watch
        check_revision
        abort "Spinel bridge changed. Rebuild and restart Godot." if rebuild_host
      end
      return unless rebuild_host || @watch || Spinel.stale?(@target, *game_objects, @host, "src/game.map") || !File.exist?(@last_mode) || File.read(@last_mode) != @mode

      # Stage both links before replacing either installed library.
      started = Spinel.clock
      dependency = rebuild_host ? link_host : @host
      library = link_game(WINDOWS ? "build/libspinel.dll.a" : dependency)
      warm_library(library) if @watch && @mac
      check_revision
      File.rename(dependency, @host) if rebuild_host
      install_game(library, retired)
      File.write(@last_mode, @mode)
      Spinel.elapsed("Link", started)
    end

    def install_game(library, retired)
      # Windows permits renaming a mapped DLL but denies overwriting it.
      previous = retired + "#{Process.pid}-#{Process.clock_gettime(Process::CLOCK_MONOTONIC, :nanosecond)}"
      moved = WINDOWS && File.exist?(@target)
      File.rename(@target, previous) if moved
      begin
        File.rename(library, @target)
      rescue SystemCallError
        File.rename(previous, @target) if moved
        raise
      end
      FileUtils.rm_f(previous) if moved
    end

    def link_host
      name = File.basename(@host)
      library = "build/#{name}"
      if WINDOWS
        system(*cxx, "-shared", "-static", bridge, @archive, "-Wl,--out-implib,build/libspinel.dll.a", "-o", library, exception: true)
        return library
      end
      flags = @mac ? ["-install_name", "@loader_path/" + name] : ["-Wl,-soname," + name, "-ldl"]
      system(*linker, bridge, @archive, *flags, "-o", library, exception: true)
      library
    end

    def link_game(dependency)
      name = File.basename(@target)
      library = "build/#{name}"
      if WINDOWS
        system(*cxx, "-shared", "-static", *game_objects, dependency, "-lws2_32", "-lbcrypt", "-o", library, exception: true)
        return library
      end
      flags = @mac ? %w[-Wl,-dead_strip -Wl,-exported_symbol,_spinel_game] : %w[-Wl,--version-script=src/game.map -Wl,-rpath,$ORIGIN]
      flags.push("-install_name", "@loader_path/" + name) if @exporting
      system(*linker, *game_objects, dependency, *flags, "-lm", "-o", library, exception: true)
      library
    end

    # Pay first dlopen cost before publication, without calling game_init.
    def warm_library(library)
      require "fiddle"
      Dir.mktmpdir(nil, "build") do |dir|
        candidate = File.expand_path(File.basename(library), dir)
        File.link(library, candidate)
        File.symlink(File.realpath(@host), File.join(dir, File.basename(@host)))
        Fiddle.dlopen(candidate)
      end
    end
  end
end
