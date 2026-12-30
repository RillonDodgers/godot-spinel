require "pathname"
require "tmpdir"
require_relative "command"
require "json"

module Project
  DRIVER = [RbConfig.ruby, "build.rb"]
  FIXTURES = Pathname("tests/fixtures")

  module_function

  def temporary_project
    Dir.mktmpdir { yield Pathname(it) }
  end

  def copy_tree(source, destination, ignore = [])
    source = Pathname(source)
    destination = Pathname(destination)
    destination.mkpath
    source.each_child do |file|
      next if ignore.any? { File.fnmatch?(it, file.basename.to_s, File::FNM_DOTMATCH) }
      target = destination / file.basename
      if file.directory? && !file.symlink?
        copy_tree(file, target, ignore)
      else
        FileUtils.copy_entry(file, target, true)
      end
    end
  end

  def stage_build(root, source: Pathname.pwd)
    files = %w[build.rb mise.toml .rufo .clang-format].map { source / it }
    FileUtils.cp(files, root, preserve: true)
    copy_tree(source / "src", root / "src", %w[__pycache__])
    copy_tree(source / "lib/build", root / "lib/build")
    FileUtils.cp(source / "lib/command.rb", root / "lib", preserve: true)
  end

  def copy_project(root, fixtures: false, clean_cpp: false)
    stage_build(root)
    project = copy_demo(root, fixtures:)
    prepare_build_cache(root, clean_cpp:)
    project
  end

  def copy_demo(root, fixtures:)
    project = root / "demo"
    copy_tree("demo", project, %w[.godot __pycache__ .export sdk bin libgame.* libspinel.*])
    copy_tree(FIXTURES, project) if fixtures
    project
  end

  def prepare_build_cache(root, clean_cpp:)
    cache = root / "build"
    cache.mkdir
    %w[extension_api.json runtime].each { File.symlink(Pathname("build/#{it}").realpath, cache / it) }
    # SCons rewrites headers when the selection changes.
    ignore = clean_cpp ? %w[*.o *.a gen .active-profile *.a.profile .sconsign* __pycache__] : []
    copy_tree("build/cpp", cache / "cpp", ignore)
  end

  private_class_method :copy_demo, :prepare_build_cache

  def clock
    Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end
end
