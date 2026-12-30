require "tmpdir"
require "pathname"
require_relative "generate"

module Spinel
  Platform = Data.define(:host, :arch, :suffix) do
    def self.current
      arch = RbConfig::CONFIG["host_cpu"]
      return new("macos", "arm64", "dylib") if RUBY_PLATFORM.include?("darwin") && arch == "arm64"
      return new("windows", "x86_64", "dll") if Gem.win_platform? && arch == "x64"
      return new("linux", arch, "so") if RUBY_PLATFORM.include?("linux") && arch == "x86_64"
      abort "Unsupported host: #{RUBY_PLATFORM}"
    end

    def name
      "#{host}-#{arch}"
    end

    def bridge
      "bin/#{name}/libspinel.#{suffix}"
    end
  end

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
    # The pinned runtime exposes no general pre-sweep hook. Keep the original
    # source untouched and reject a changed collector before compiling it.
    def self.collector(output, template, flags, headers, archive)
      source = "#{headers}/sp_gc.c"
      generated = output.sub(/\.o$/, ".c")
      marker = "if (sp_ivt_n) sp_ivt_mark(full, sp_ivt_drain);"
      code = File.read(source)
      raise "Unsupported Spinel collector" unless code.scan(marker).one?
      code.sub!(marker, marker + "\n  trace_bindings(full);")
      Spinel.update(generated, File.read(template).sub('#include "sp_gc.c"') { code })
      new(output, generated, flags, source, template, archive)
    end

    def initialize(output, source, args, *dependencies)
      @output, @source, @args, @dependencies = output, source, args, dependencies
    end

    def needs_build?
      Spinel.stale?(@output, @source, *@dependencies, __FILE__)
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
    attr_accessor :cc, :cxx

    # All generated paths are relative to the locked project cache. Keep absolute
    # project names out of compiler arguments and generated require_relative calls.
    def initialize(project:, bindings:, support:, native:, runtime:, archive:, host:, target:, mode:)
      @project, @bindings, @support, @native = project, bindings, support, native
      @headers, @archive, @host, @target = runtime, archive, host, target
      @cc, @cxx = RUBY_PLATFORM.include?("darwin") ? [["cc"], ["c++"]] : [["gcc"], ["g++"]]
      @cc << "-I#{runtime}/win32" if WINDOWS
      @editor = %w[editor watch].include?(mode)
      @exporting = mode == "release"
      @watch = mode == "watch"
      @mac = RUBY_PLATFORM.include?("darwin")
      @mode = @editor ? "editor" : "optimized"
      @last_mode = @exporting ? "export-linked-mode" : "linked-mode"
      @game = "game-#{@mode}.o"
      @scripts, @runtime, @collector = %w[scripts.o runtime.o module_gc.o]
    end

    def main
      @initial = revision
      started = Spinel.clock
      ScriptGenerator.new(@project, @bindings, @support).main
      Spinel.elapsed("Generation", started)
      compile
      link
      puts "SPINEL_GAME " + Digest::SHA256.file(@target).hexdigest if @watch
      Spinel.elapsed("Native build total", started)
    ensure
      check_revision
    end

    def revision
      Spinel.ruby_files(@project).to_h { [it, File.stat("#{@project}/#{it}").then { |f| [f.ctime, f.mtime, f.size] }] }
    rescue Errno::ENOENT
      nil
    end

    def check_revision
      return if @initial && revision == @initial
      # A retry must run Spinel even if the edit was reverted.
      FileUtils.rm_f("flags")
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
      flags = cxx + %W[-std=c++17 -I. -I#{@bindings} -fPIC -fvisibility=hidden]
      units = [CompileUnit.new(@scripts, "#{@native}/module.cpp", flags, "scripts.inc", "#{@bindings}/fingerprint.h", "#{@native}/scripts.h")]
      if File.exist?("#{@native}/module_gc.o")
        @collector = "#{@native}/module_gc.o"
      else
        flags = cc + %W[-O2 -ffp-contract=off -fPIC -I#{@headers} -I#{@headers}/regexp -I#{@headers}/regexp/shim]
        units << CompileUnit.collector(@collector, "#{@native}/module_gc.c", flags, @headers, @archive)
      end
      units
    end

    def compile_gameplay
      flags = [*cc, "-fPIC", *spinel, "-I.", "-I#{@headers}", "-I#{@headers}/regexp", "-Wno-comment", "-Wno-unused-value"]
      deps = ["cflags", @archive]
      CompileUnit.new(@runtime, "#{@native}/runtime.c", [*flags, "-O2"], "game.h", *deps).compile
      flags << (@editor ? "-O0" : "-O2")
      flags << "-Wno-parentheses-equality" if @mac
      if @editor && @mac
        pch = "game.pch"
        flags << "-DSPINEL_EXT_KERNEL=1"
        CompileUnit.new(pch, "#{@headers}/spinel_rt.h", [*flags, "-x", "c-header"], *deps).compile
        flags.push("-include-pch", pch)
        deps << pch
      end
      CompileUnit.new(@game, "game.c", flags, *deps).compile
    end

    def spinel
      flags = "flags"
      inputs = %W[entry.rb ruby-sources.sha256 #{@support}/game.rb compiled.rb #{@bindings}/spinel.rbs] + [__FILE__]
      inputs << "#{@support}/variants.rb" if File.exist?("#{@support}/variants.rb")
      if Spinel.stale?(flags, *inputs) || !%w[game.h game.c].all? { File.exist?(it) }
        started = Spinel.clock
        FileUtils.mkdir_p("spinel")
        output, status = Open3.capture2(*%W[spinel entry.rb --rbs #{@bindings}/spinel.rbs -c -o spinel/game.c --ext-init game_init --ext-entry Game.dispatch --print-build])
        exit(status.exitstatus || 1) unless status.success?
        %w[game.c game.h].each { Spinel.update(it, File.read("spinel/#{it}")) }
        File.write(flags, output)
        Spinel.elapsed("Spinel", started)
      end
      options = File.readlines(flags).grep(/\A(cflag|define) /).map { it.split[1] }
      Spinel.update("cflags", options.join("\n"))
      options
    end

    def game_objects
      [@scripts, @runtime, @collector, @game, @archive]
    end

    def linker
      @mac ? %w[c++ -dynamiclib] : %w[g++ -shared -Wl,-z,defs]
    end

    def link
      retired = @target + ".retired-"
      Dir.glob(retired + "*").each { FileUtils.rm_f(it) } if WINDOWS
      check_revision
      return unless @watch || Spinel.stale?(@target, *game_objects, @host, "#{@native}/game.map") ||
                    !File.exist?(@last_mode) || File.read(@last_mode) != @mode

      started = Spinel.clock
      library = link_game(@host)
      warm_library(library) if @watch && @mac && File.dirname(@target) == File.dirname(@host)
      check_revision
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

    def link_game(dependency)
      name = File.basename(@target)
      library = "#{name}.tmp"
      if WINDOWS
        system(*cxx, "-shared", "-static", *game_objects, dependency, "-lws2_32", "-lbcrypt", "-o", library, exception: true)
        return library
      end
      flags = @mac ? %w[-Wl,-dead_strip -Wl,-exported_symbol,_spinel_game] : %W[-Wl,--version-script=#{@native}/game.map -Wl,-rpath,$ORIGIN/../../addons/godot_spinel/bin/linux-x86_64]
      flags.push("-install_name", "@loader_path/" + name) if @exporting
      system(*linker, *game_objects, dependency, *flags, "-lm", "-o", library, exception: true)
      library
    end

    # Pay first dlopen cost before publication, without calling game_init.
    def warm_library(library)
      require "fiddle"
      Dir.mktmpdir(nil, ".") do |dir|
        candidate = File.expand_path(File.basename(library), dir)
        File.link(library, candidate)
        File.symlink(File.realpath(@host), File.join(dir, File.basename(@host)))
        Fiddle.dlopen(candidate)
      end
    end
  end
end
