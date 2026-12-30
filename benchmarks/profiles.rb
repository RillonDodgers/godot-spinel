require "optparse"
require "shellwords"
require_relative "../tools/project"

module Profiles
  extend self
  include Project

  def summary(rows)
    rows.flat_map(&:keys).uniq.sort.to_h do |key|
      samples = rows.map { it.fetch(key, 0) }.sort
      median = (samples[samples.size / 2] + samples[(samples.size - 1) / 2]) / 2.0
      [key, [median.round(2), samples[(0.95 * samples.size).ceil - 1].round(2)]]
    end
  end

  def rss(report)
    Integer(report[/(\d+)\s+maximum resident set size/, 1])
  end

  def play(root, env, samples)
    project = root / "demo"
    addon = project / "addons/godot_spinel"
    FileUtils.cp(%w[tests/reload/editor.gd benchmarks/tick.gd], addon)
    config = addon / "plugin.cfg"
    config.write(config.read.gsub("development.gd", "editor.gd"))
    (project / "project.godot").open("a") do |file|
      file.puts <<~CONFIG

                  [autoload]
                  Observer="*res://addons/godot_spinel/tick.gd"

                  [editor]
                  run/main_run_args="--headless"
                CONFIG
    end
    # Timestamp the actual debugger request in this disposable plugin only.
    plugin = addon / "plugin.gd"
    request = "debugger_plugin.reload_game(digest)"
    raise "Missing debugger request" unless plugin.read.include?(request)
    plugin.write(plugin.read.gsub(request, "print(\"REQUEST \", Time.get_unix_time_from_system() * 1000)\n\t\t\t" + request))
    player = project / "platform_player.rb"
    source = player.read
    state = project / ".godot"
    ticks = state / "ticks"
    log = root / "play.log"
    rows = []
    editor = Process.detach(spawn(env, "mise", "exec", "--", "godot", "--headless", "--editor", "--path", project.to_s, out: log.to_s, err: [:child, :out]))
    first = previous = nil
    begin
      (0..samples).each do |i|
        if i.positive?
          saved = Time.now.to_f * 1000
          player.write(source.gsub("* speed", "* speed * #{i + 1}.0"))
        end
        deadline = clock + 25
        until ticks.exist? && ticks.read.count("\n") > i
          raise log.read unless editor.alive? && clock < deadline
          sleep 0.005
        end
        tick, pid, scene, velocity = JSON.parse(ticks.readlines.fetch(i))
        raise "Unexpected velocity #{velocity} at #{i}" unless velocity == 360 * (i + 1)
        if i.positive?
          raise "Unexpected process or scene" unless pid == first && scene != previous
          rows << { "save_to_tick" => tick - saved }
        else
          first = pid
        end
        previous = scene
      end
    ensure
      FileUtils.touch(state / "stop")
      Process.kill("KILL", editor.pid) unless editor.join(10)
      editor.join
    end
    text = log.read
    requests = text.scan(/REQUEST ([\d.]+)/).flatten
    raise text unless editor.value.success? && !text.include?("ERROR:") && requests.size == samples
    rows.zip(requests, ticks.readlines.drop(1)).each do |row, request, line|
      row["restart"] = JSON.parse(line).first - Float(request)
    end
    player.write(source)
    rows
  end

  class Comparison
    include Project

    def initialize(root, profile, samples, extra)
      @root, @samples = root, samples
      @project = copy_project(root, clean_cpp: true)
      %w[signal_probe.rb check_platformer.gd].each { FileUtils.cp(FIXTURES / it, @project) }
      @cache = root / "build"
      @addon = @project / "addons/godot_spinel"
      extra.times do |i|
        (@project / "extra_#{i}.rb").write(<<~SOURCE)
          class Extra#{i} < Godot::Node2D
            def _physics_process(delta)
              self.position = Godot::Vector2.new(position.x + delta, position.y)
            end
          end
        SOURCE
      end
      # Measure just the compiler, excluding SCons, Clang and the game.
      wrapper = root / "spinel"
      compiler = ENV.fetch("PATH").split(":").map { File.join(it, "spinel") }.find { File.executable?(it) } or raise "Missing spinel"
      wrapper.write("#!/bin/sh\nexec /usr/bin/time -l -o #{Shellwords.escape((@cache / "rss").to_s)} #{Shellwords.escape(compiler)} \"$@\"\n")
      wrapper.chmod(0o755)
      @env = { "SPINEL_PROFILE" => profile, "PATH" => "#{root}:#{ENV.fetch("PATH")}" }
      puts "#{profile} #{extra}"
      coverage, status = Open3.capture2(@env, *DRIVER, "coverage", chdir: root)
      raise coverage unless status.success?
      @data = { "coverage" => coverage, "median_p95" => {} }
    end

    def measure(mode = "editor")
      report = @cache / "rss"
      FileUtils.rm_f(report)
      started = clock
      # Phase timings are written to stderr by the driver.
      log, status = Open3.capture2e(@env, *DRIVER, mode, "--timing", chdir: @root)
      raise log unless status.success?
      row = { "wall" => ((clock - started) * 1000).round(2) }
      log.scan(/^(.+?) +([\d.]+) ms$/) { |label, value| row[label] = Float(value) }
      row["compiler_bytes"] = Profiles.rss(report.read) if report.exist?
      row
    end

    def record(name, rows)
      @data[name] = rows
      stats = Profiles.summary(rows)
      @data["median_p95"][name] = stats
      puts "#{name} #{stats}"
    end

    def sizes(files)
      files.to_h { [it.basename.to_s, it.size] }
    end

    def compare
      record("clean", [measure])
      @data["scripts"] = (@cache / "scripts.inc").read.scan("res://").size
      @data["input_bytes"] = sizes(@cache.glob("{bindings,compiled}.rb"))
      files = @cache.glob("{*.o,bindings.*,binding-names.json,profile.json,flags,*.sha256,*.rb}") + @addon.glob("lib*.dylib")
      stamps = files.to_h { [it, it.mtime] }
      warm = Array.new(@samples) { measure }
      raise warm.inspect if warm.any? { |row| row.keys.any? { %w[Spinel Link].include?(it) || it.end_with?(".o", ".pch") } }
      record("unchanged", warm)
      stamps.each { |path, stamp| raise path.to_s unless path.mtime == stamp }
      @data["sizes"] = sizes(@addon.glob("lib*.dylib"))
      measure_game
      record("play", Profiles.play(@root, @env, @samples))
      measure
      player = @project / "platform_player.rb"
      measure_edit("gameplay", player, "* speed", "* speed * 1.5")
      measure_edit("helper", @project / "lib/movement.rb", "120.0", "140.0")
      measure_edit("default", player, "360.0", "380.0")
      [@cache / "ruby.o", @addon / "libspinel.dylib", @cache / "binding-names.json"].each do |path|
        raise path.to_s unless path.mtime == stamps.fetch(path)
      end
      player.write(player.read.gsub("* speed", "* speed * 1.25"))
      record("release", [measure("release")])
      @data["release_sizes"] = sizes(@addon.glob(".export/lib*.dylib"))
      @data
    end

    def measure_game
      godot = output("mise", "which", "godot")
      args = [godot, "--headless", "--path", @project.to_s]
      import_project(args)
      log, errors, status = Open3.capture3("/usr/bin/time", "-l", *args, "--fixed-fps", "60", "--script", "check_platformer.gd")
      raise log + errors unless status.success? && log.include?("PASS:") && !errors.include?("ERROR:")
      @data["godot_bytes"] = Profiles.rss(errors)
    end

    def import_project(args)
      # Godot 4.8 can report a shutdown crash even with a successful exit.
      2.times do |attempt|
        log, status = capture(*args, "--import", timeout: 180)
        crashed = log.include?("handle_crash: Program crashed")
        return if status.success? && !crashed && !log.include?("ERROR:")
        raise log unless attempt.zero? && crashed && log.include?("editor/editor_node.cpp")
        warn "Godot crashed on editor shutdown. Retrying import once."
      end
    end

    def measure_edit(label, path, old, new)
      source = path.read
      raise "Missing #{old} in #{path}" unless source.include?(old)
      rows = Array.new(@samples) do |i|
        path.write(i.odd? ? source : source.gsub(old, new))
        row = measure
        raise row.inspect unless row["Spinel"] && row["Link"] && !row.key?("ruby.o")
        row
      end
      record(label, rows)
      if @samples.odd?
        path.write(source)
        measure
      end
    end
  end

  def main(args)
    samples = 6
    extra = [0, 32]
    path = Pathname("build/profiles.json")
    parser = OptionParser.new do |opts|
      opts.on("--samples N", Integer) { samples = it }
      opts.on("--extra N ...", Integer) do |n|
        extra = [n]
        extra << Integer(args.shift, 10) while args.first && !args.first.start_with?("-")
      end
      opts.on("--output PATH") { path = Pathname(it) }
    end
    parser.parse!(args)
    abort parser.to_s unless args.empty?
    abort "Use positive samples and nonnegative script counts" if samples < 1 || extra.min < 0
    report = {
      machine: RUBY_PLATFORM, cpu: output("sysctl", "-n", "machdep.cpu.brand_string"),
      memory: output("sysctl", "-n", "hw.memsize"), ruby: RUBY_VERSION,
      godot: output("mise", "exec", "--", "godot", "--version"), spinel: output("spinel", "--version"),
      cc: output("cc", "--version"), samples: samples, mise: output("mise", "--version"),
      godot_cpp: File.exist?("build/cpp/.git") ? output("git", "-C", "build/cpp", "rev-parse", "HEAD") : File.read("build/cpp/.revision").strip,
      cache: "fresh objects per project, local API, runtime and godot-cpp sources, warm edits",
    }
    puts report, "Times in ms, pairs are median and p95"
    extra.product(%w[demo expanded]).each do |count, name|
      temporary_project do |root|
        report["#{name}+#{count}"] = Comparison.new(root, name, samples, count).compare
        path.write(JSON.pretty_generate(report) + "\n")
      end
    end
  end
end

if $PROGRAM_NAME == __FILE__
  $stdout.sync = true
  Profiles.main(ARGV)
end
