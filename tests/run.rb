require "optparse"
require_relative "support"
include Checks

def scenes(display)
  temporary_project do |root|
    project = copy_project(root, fixtures: true)
    system(*DRIVER, chdir: root, exception: true)
    system("mise", "exec", "--", "godot", "--headless", "--path", project.to_s, "--import", exception: true)
    %w[check_inventory.gd check_exports.rb check_bindings.rb check_animation.gd check_resources.gd check.rb check_stream.rb].each { run(project, "--script", it) }
    [30, 60, 120].each do |fps|
      %w[check_platformer.gd check_motion.rb].each { run(project, "--script", it, fps:) }
    end
    if display
      run(project, "--script", "check_mouse.rb", display: true)
    else
      puts "SKIP mouse mode (requires --display and a native display)"
    end
  end
end

display = false
OptionParser.new do |parser|
  parser.on("--display", "Also test native mouse mode") { display = true }
  parser.parse!
  abort parser.to_s unless ARGV.empty?
end

ruby = RbConfig.ruby
system(ruby, "-e", 'Dir["tests/test_*.rb"].each { require_relative it }', exception: true)
system(*DRIVER, exception: true)
%w[rbs exports iteration reload auto_reload].each { system(ruby, "tests/check_#{it}.rb", exception: true) }
scenes(display)
%w[probe expanded].each do |profile|
  system({ "SPINEL_PROFILE" => profile }, ruby, "tests/check_families.rb", exception: true)
end
template = File.expand_path("~/Library/Application Support/Godot/export_templates/4.8.stable/macos.zip")
if RUBY_PLATFORM.include?("darwin") && File.exist?(template)
  system(ruby, "tests/check_macos_export.rb", exception: true)
else
  puts "SKIP standalone export (requires Apple Silicon and Godot 4.8 macOS template)"
end
