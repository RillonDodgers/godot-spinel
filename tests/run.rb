require "optparse"
require_relative "../lib/command"

display = unit = false
scene = node = family = nil
started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
OptionParser.new do |parser|
  parser.on("--unit", "Run just the fast Ruby tests") { unit = true }
  parser.on("--node CLASS", "Compile one generated node check") { node = it }
  parser.on("--family CLASS", "Compile checks for one runtime subtree") { family = it }
  parser.on("--scene NAME", "Run one integration check") { scene = it }
  parser.on("--display", "Also test native mouse mode") { display = true }
  parser.parse!
  abort parser.to_s unless ARGV.empty? && [unit, scene, node, family].count { it } <= 1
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
%w[rbs exports iteration reload auto_reload].each { integration(it) }
integration("scenes", "SPINEL_TEST_DISPLAY" => display ? "1" : "0")
integration("families")

template = File.expand_path("~/Library/Application Support/Godot/export_templates/4.8.stable/macos.zip")
if RUBY_PLATFORM.include?("darwin") && File.exist?(template)
  integration("macos_export")
else
  puts "SKIP standalone export (requires Apple Silicon and Godot 4.8 macOS template)"
end
