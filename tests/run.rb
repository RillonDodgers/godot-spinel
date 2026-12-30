require "optparse"
require_relative "../lib/command"

display = false
OptionParser.new do |parser|
  parser.on("--display", "Also test native mouse mode") { display = true }
  parser.parse!
  abort parser.to_s unless ARGV.empty?
end

def integration(name, env = {})
  Command.run(env, RbConfig.ruby, "tests/integration/test_#{name}.rb", "--verbose")
end

# Keep the fast suite independent of generated artifacts and native libraries.
Command.run(RbConfig.ruby, "-e", 'Dir["tests/unit/test_*.rb"].each { require_relative it }')
integration("build_cli")

Command.run(RbConfig.ruby, "build.rb")
%w[rbs exports iteration reload auto_reload].each { integration(it) }
integration("scenes", "SPINEL_TEST_DISPLAY" => display ? "1" : "0")
%w[probe expanded].each { |profile| integration("families", "SPINEL_PROFILE" => profile) }

template = File.expand_path("~/Library/Application Support/Godot/export_templates/4.8.stable/macos.zip")
if RUBY_PLATFORM.include?("darwin") && File.exist?(template)
  integration("macos_export")
else
  puts "SKIP standalone export (requires Apple Silicon and Godot 4.8 macOS template)"
end
