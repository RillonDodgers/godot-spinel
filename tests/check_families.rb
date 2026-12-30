require_relative "support"
include Checks

ENV["SPINEL_PROFILE"] ||= "probe"
temporary_project do |root|
  project = copy_project(root, fixtures: true)
  cache = root / "build"
  # The intermediate selection exists only in this disposable copy.
  (root / "src/selection.rb").open("a") { it.puts 'Spinel::PROFILES["probe"] = %w[meters geometry]' }
  Dir["tests/families/*"].each do |source|
    next if File.basename(source) == "expanded.rb" && ENV["SPINEL_PROFILE"] != "expanded"
    FileUtils.cp(source, project)
  end
  build(root, ENV["SPINEL_PROFILE"])
  system(RbConfig.ruby, File.expand_path("tests/check_rbs.rb"), chdir: root, exception: true)
  run(project, "--script", "check.gd")
  outputs = { "profile.json" => "ProgressBar", "bindings.rb" => "get_progress_bar", "bindings.rbs" => "get_progress_bar", "bindings.inc" => "gs_progressbar_", "export_rules.inc" => "get_progress_bar" }.transform_keys { cache / it }
  outputs.each { |path, key| assert(path.read.include?(key), path) }
  FileUtils.rm_f(%w[probe.rb expanded.rb probe.tscn check.gd].map { project / it })
  ENV["SPINEL_PROFILE"] = "demo"
  build(root, "Remove optional families")
  outputs.each { |path, key| assert(!path.read.include?(key), path) }
  compare_clean(root, "check_bindings.rb")
  files = [*outputs.keys, cache / "binding-names.json", game_cache(root) / "flags", *cache.glob("*.o"), *cache.glob("cpp/bin/*.a"), *game_cache(root).glob("*.o"), bridge(project), gameplay(project)]
  stamps = files.to_h { [it, it.mtime] }
  build(root, "Unchanged demo")
  stamps.each { |path, stamp| assert(path.mtime == stamp, path) }
  puts "PASS: optional family removal and unchanged build"
end
