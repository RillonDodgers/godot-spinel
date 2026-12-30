require_relative "ruby/build_native"

module Spinel
  def build_project(project, sdk, cache, mode)
    windows = Gem.win_platform?
    runtime = File.join(Open3.capture2("mise", "where", "spinel@2026.12.22.1").first.strip.tr("\\", "/"), windows ? "lib" : "lib/spinel/lib")
    FileUtils.mkdir_p(cache)
    Dir.chdir(cache) do
      File.open("build.lock", "w") do |lock|
        lock.flock(File::LOCK_EX)
        sdk = Pathname(sdk).relative_path_from(Pathname.pwd).to_s
        project = Pathname(project).relative_path_from(Pathname.pwd).to_s
        native = "#{sdk}/native"
        archive = windows ? "#{runtime}/libspinel_rt.a" : "#{native}/libspinel_rt_pic.a"
        host = windows ? "#{native}/libspinel.dll.a" : "#{sdk}/../bin/linux-x86_64/libspinel.so"
        NativeBuild.new(project:, bindings: "#{sdk}/bindings", support: "#{sdk}/ruby", native:,
                        runtime:, archive:, host:, target: windows ? "libgame.dll" : "libgame.so", mode:).main
      end
    end
  end
end

begin
  Spinel.timing = ARGV.delete("--timing")
  project = File.expand_path(ARGV.fetch(0))
  abort "Expected a Godot project" unless File.file?("#{project}/project.godot")
  Spinel.build_project(project, __dir__, "#{project}/.godot/spinel", ARGV.fetch(1, "editor"))
rescue ArgumentError, RuntimeError, SystemCallError => error
  abort error.message
end
