require "digest"
require "optparse"
require "tempfile"
require_relative "../lib/project"

module GameplayBench
  HERE = Pathname(__dir__)
  NET = Pathname("build/net").expand_path
  OUT = Pathname("build/bench").expand_path

  class Runner
    include Project

    def initialize(args)
      @languages = (NET / "macos.zip").exist? ? %w[rb gd cs] : %w[rb gd]
      @runs = 5
      @name = "results"
      @binaries = {}
      parser = OptionParser.new do |opts|
        opts.on("--languages LANG ...", "Space-separated subset of rb gd cs") do |lang|
          @languages = [lang]
          @languages << args.shift while args.first && !args.first.start_with?("-")
        end
        opts.on("--runs N", Integer) { @runs = it }
        opts.on("--name NAME") { @name = it }
        opts.on("--profile") { @profile = true }
        opts.on("--soak") { @soak = true }
      end
      parser.parse!(args)
      abort parser.to_s unless args.empty? && (@languages - %w[rb gd cs]).empty?
      abort "--profile requires rb" if @profile && !@languages.include?("rb")
      abort "Specify each language once" unless @languages.uniq == @languages
      abort "Specify a positive process count and a simple output name" if @runs < 1 || @name.empty? || File.basename(@name) != @name
    end

    def main
      OUT.mkpath
      @results = metadata
      Dir.mktmpdir(nil, OUT) do |temp|
        @languages.each do |language|
          root = Pathname(temp) / language
          root.mkdir
          @binaries[language] = BenchmarkProject.new(root, language).build
        end
        @runs.times do |i|
          @languages.rotate(i).each { |language| record(measure(language)) }
        end
        measure("rb", profile: OUT / "#{@name}.sample") if @profile
        if @soak
          @languages.each do |language|
            puts "Soak #{language}"
            (OUT / "#{@name}-#{language}-soak.json").write(JSON.generate(measure(language, soak: true)))
          end
        end
      end
      print_summary
    end

    def metadata
      results = {
        "cpu" => Command.output("sysctl", "-n", "machdep.cpu.brand_string"),
        "os" => Command.output("sw_vers"),
        "spinel" => Command.output("spinel", "--version"),
        "compiler" => Command.output("cc", "--version"),
        "ref" => Command.output("git", "rev-parse", "HEAD"),
        "flags" => "-O2 template_release arm64 --headless --fixed-fps 60",
        "runs" => [],
        "bridge_sha256" => Digest::SHA256.file("src/ruby.cpp").hexdigest,
      }
      results["sdk"] = Command.output("dotnet", "--version") if @languages.include?("cs")
      results
    end

    def measure(language, profile: nil, soak: false)
      Measurement.new(@binaries.fetch(language), language, soak).run(profile)
    end

    def record(run)
      tests = run.fetch("tests")
      state = tests.transform_values { it.fetch("state") }
      @results["checks"] ||= state
      raise "Divergent benchmark state: #{state}" unless @results["checks"] == state
      @results["runs"] << run
      puts "#{run["language"]} #{tests.transform_values { it.fetch("p50") }}"
      (OUT / "#{@name}.json").write(JSON.generate(@results))
    end

    def print_summary
      @languages.each do |language|
        runs = @results["runs"].select { it["language"] == language }
        puts "#{language} median of process medians (us)"
        @results.fetch("checks").each_key do |name|
          values = runs.map { it["tests"][name]["p50"] }.sort
          median = (values[values.size / 2] + values[(values.size - 1) / 2]) / 2.0
          puts [name, median, values.min, values.max].join(" ")
        end
      end
    end
  end

  class BenchmarkProject
    include Project

    def initialize(root, language)
      @root, @language = root, language
      @project = copy_project(root)
      @engine = Command.output("mise", "which", "godot")
    end

    def build
      configure
      case @language
      when "rb"
        system(*DRIVER, "editor", chdir: @root, exception: true)
      when "cs"
        dotnet("new", "sln", "-n", "Bench", "--format", "sln")
        dotnet("sln", "add", "Bench.csproj")
        dotnet("build", "Bench.csproj")
      end
      export
    end

    def configure
      config = @project / "project.godot"
      settings = config.read.gsub("platformer.tscn", "Driver.tscn")
      adapt_scenes
      if @language == "rb"
        instrument_gc
      else
        FileUtils.rm_r(@project / "addons")
        @project.glob("**/*.rb*").each(&:unlink)
        settings = settings.gsub('enabled=PackedStringArray("res://addons/godot_spinel/plugin.cfg")', "")
      end
      install_fixtures
      settings = configure_dotnet(settings) if @language == "cs"
      config.write(settings)
    end

    def adapt_scenes
      @project.glob("*.tscn").each do |path|
        stem = path.basename(".tscn").to_s
        if !%w[platformer platform coin hazard section ingot_icon].include?(stem)
          path.unlink
        elsif @language == "rb" && stem == "platformer"
          # Keep the coin-only workload shared with GDScript and C#.
          path.write(path.read.gsub('script = ExtResource("2_world")', "script = ExtResource(\"2_world\")\nspawn_ingots = false"))
        elsif @language != "rb"
          scene = path.read
          %w[coin hazard platform_player platformer].each do |old|
            name = old.split("_").map(&:capitalize).join
            scene = scene.gsub("#{old}.rb", "#{name}.#{@language}")
          end
          path.write(scene)
        end
      end
    end

    def instrument_gc
      gc = @root / "src/module_gc.c"
      stats = <<~'C'

        fprintf(stderr, "GCSTAT %llu %llu %.0f\n", sp_gc_stat_collections,
                sp_gc_stat_fulls, sp_gc_stat_seconds * 1e6);
      C
      gc.write(gc.read.gsub("    // The generated") { stats + "    // The generated" })
    end

    def install_fixtures
      copy_tree(HERE / @language, @project)
      FileUtils.cp(HERE / "driver.gd", @project)
      %w[Driver Listener Tick KernelBench].each do |name|
        base = name == "Driver" ? "Node" : "Node2D"
        script = name == "Driver" ? "driver.gd" : "#{name}.#{@language}"
        (@project / "#{name}.tscn").write(<<~SCENE)
          [gd_scene format=3]
          [ext_resource type="Script" path="res://#{script}" id="1"]
          [node name="#{name}" type="#{base}"]
          script = ExtResource("1")
        SCENE
      end
    end

    def configure_dotnet(settings)
      app = NET / "Godot_mono.app/Contents"
      @engine = app / "MacOS/Godot"
      packages = app / "Resources/GodotSharp/Tools/nupkgs"
      (@root / "NuGet.Config").write(<<~XML)
        <configuration><packageSources>
        <add key="godot" value="#{packages}"/></packageSources></configuration>
      XML
      (@project / "export_presets.cfg").open("a") { it.puts %Q[custom_template/release="#{NET}/macos.zip"] }
      settings.gsub('"4.8",', '"4.8", "C#",') + "\n[dotnet]\nproject/assembly_name=\"Bench\"\n[autoload]\nStatsObserver=\"*res://Stats.cs\"\n"
    end

    def dotnet(*args)
      system("dotnet", *args, chdir: @project, exception: true)
    end

    def export
      dest = @root / "Bench.app"
      log, status = Command.capture(@engine, "--headless", "--path", @project, "--export-release", "macOS", dest, chdir: @project, timeout: 240)
      errors = log.lines.grep(/ERROR:/)
      raise log unless status.success?
      if @language == "cs" && errors.size == 1 && errors.first.start_with?("ERROR: Export .NET Project: Failed to build project.")
        # The macOS editor can select an older SDK ahead of PATH.
        puts "Publishing managed payload with PATH SDK"
        data = dest / "Contents/Resources/data_Bench_macos_arm64"
        dotnet("publish", "Bench.csproj", "-c", "ExportRelease", "-r", "osx-arm64", "--self-contained", "true", "-p:GodotTargetPlatform=macos", "-o", data.to_s)
      elsif errors.any? || (@language == "rb" && !log.include?("optimized gameplay ready"))
        raise log
      end
      (dest / "Contents/MacOS").children.fetch(0)
    end
  end

  class Measurement
    include Project

    def initialize(binary, language, soak = false)
      @binary, @language, @soak = binary, language, soak
    end

    def run(profile = nil)
      rss = []
      log = Tempfile.create do |stdout|
        Tempfile.create do |stderr|
          start = clock
          args = @soak ? %w[365000 -- --soak] : ["21000"]
          process = Process.detach(spawn(@binary.to_s, "--headless", "--fixed-fps", "60", "--quit-after", *args, out: stdout, err: stderr))
          begin
            system("sample", process.pid.to_s, "4", "1", "-file", profile.to_s, exception: true) if profile
            monitor(process, start, rss)
          ensure
            Process.kill("KILL", process.pid) if process.alive?
            process.join
          end
          text = File.read(stdout.path) + "\n" + File.read(stderr.path)
          raise text[0, 3000] + text[-1000, 1000].to_s unless process.value.success? && !text.match?(/ERROR:|INVALID|Ruby error/)
          text
        end
      end
      parse(log, rss)
    end

    def monitor(process, start, rss)
      while process.alive?
        elapsed = clock - start
        raise "Timeout running #{@language}" if elapsed > 90
        value = Open3.capture3("ps", "-o", "rss=", "-p", process.pid.to_s).first.strip
        rss << [elapsed.round(3), Integer(value)] unless value.empty?
        sleep 0.1
      end
    end

    def parse(log, rss)
      tests = {}
      record = { "language" => @language, "rss_seconds_kib" => rss, "tests" => tests }
      log.each_line(chomp: true) do |line|
        case line
        when /\AGodot Engine/
          record["engine"] = line
        when /\ABEGIN /
          record["startup_us"] = Integer(line.split.fetch(1))
        when /\AGCSTAT /
          record["collections"], record["full"], record["gc_us"] = line.split.drop(1).map { Integer(it) }
        when /\ADATA /
          test = JSON.parse(line.delete_prefix("DATA "))
          summarize(test)
          key = test.delete("name")
          key += tests.size.to_s if @soak
          tests[key] = test
        end
      end
      expected = @soak ? 20 : 10
      unless tests.size == expected && record["startup_us"] && (@language == "gd" || record["gc_us"])
        raise log[0, 2000] + log[-500, 500].to_s
      end
      record
    end

    def summarize(test)
      sample = test.fetch("us").drop(test.fetch("warm")).sort
      test["elapsed_us"] = sample.sum
      test["per_second"] = test.fetch("units") * sample.size * 1e6 / test.fetch("elapsed_us")
      [50, 95, 99].each do |pct|
        test["p#{pct}"] = sample.fetch((sample.size * pct).fdiv(100).ceil - 1)
      end
    end
  end
end

if $PROGRAM_NAME == __FILE__
  $stdout.sync = true
  GameplayBench::Runner.new(ARGV).main
end
