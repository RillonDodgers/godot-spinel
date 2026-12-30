require "optparse"
require_relative "../lib/command"

display = unit = false
scene = node = family = nil
jobs = 1
started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
OptionParser.new do |parser|
  parser.on("--jobs N", Integer, "Run independent integration suites concurrently") { jobs = it }
  parser.on("--unit", "Run just the fast Ruby tests") { unit = true }
  parser.on("--node CLASS", "Compile one generated node check") { node = it }
  parser.on("--family CLASS", "Compile checks for one runtime subtree") { family = it }
  parser.on("--scene NAME", "Run one integration check") { scene = it }
  parser.on("--display", "Also test native mouse mode") { display = true }
  parser.parse!
  abort parser.to_s unless jobs.positive? && ARGV.empty? && [unit, scene, node, family].count { it } <= 1
end

def integration(name, env = {})
  Command.run(env, RbConfig.ruby, "tests/integration/test_#{name}.rb", "--verbose")
end

at_exit { warn format("Test command: %.2f s", Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) }
if node || family
  integration("generated", "SPINEL_NODE" => node, "SPINEL_FAMILY" => family)
  exit
end
if scene
  abort "Unknown scene check: #{scene}" unless File.read("tests/integration/test_scenes.rb").lines.any? { it.strip == "def test_#{scene}" }
  Command.run({ "SPINEL_FOCUSED" => "1", "SPINEL_TEST_DISPLAY" => display ? "1" : "0" },
              RbConfig.ruby, "tests/integration/test_scenes.rb", "--name", "test_#{scene}", "--verbose")
  exit
end

# Keep the fast suite independent of generated artifacts and native libraries.
Command.run(RbConfig.ruby, "-e", 'Dir["tests/unit/test_*.rb"].each { require_relative it }')
exit if unit
integration("build_cli")

Command.run(RbConfig.ruby, "build.rb")
%w[rbs exports].each { integration(it) }

# Each job owns its own project and build directory. Keep the editor and
# archive checks in the parent until the shared inputs have been prepared.
suites = %w[auto_reload iteration scenes reload families]
template = File.expand_path("~/Library/Application Support/Godot/export_templates/4.8.stable/macos.zip")
if RUBY_PLATFORM.include?("darwin") && File.exist?(template)
  suites.insert(1, "macos_export")
else
  puts "SKIP standalone export (requires Apple Silicon and Godot 4.8 macOS template)"
end

pending = Queue.new
suites.each { pending << it }
pending.close
workers = [jobs, suites.length].min.times.map do
  Thread.new do
    while (name = pending.pop)
      env = name == "scenes" ? { "SPINEL_TEST_DISPLAY" => display ? "1" : "0" } : {}
      integration(name, env)
    end
  end
end
# Wait for cleanup in every project, including when a sibling failed.
failures = workers.filter_map do |worker|
  worker.value
  nil
rescue StandardError => error
  error
end
raise failures.first if failures.any?
