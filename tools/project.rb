require "pathname"
require "tmpdir"
require "open3"
require "json"

module Project
  extend self
  DRIVER = [RbConfig.ruby, "build.rb"]
  FIXTURES = Pathname("tests/fixtures")

  def temporary_project
    Dir.mktmpdir { |path| yield Pathname(path) }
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

  def copy_project(root, fixtures: false, clean_cpp: false)
    project = root / "demo"
    FileUtils.cp(%w[build.rb mise.toml .rufo .clang-format], root, preserve: true)
    %w[demo src].each { |name| copy_tree(name, root / name, %w[.godot __pycache__ .export sdk bin libgame.* libspinel.*]) }
    copy_tree(FIXTURES, project) if fixtures
    cache = root / "build"
    cache.mkdir
    %w[extension_api.json runtime].each { |name| File.symlink(Pathname("build/#{name}").realpath, cache / name) }
    # SCons rewrites headers when the selection changes.
    ignore = clean_cpp ? %w[*.o *.a gen .active-profile *.a.profile .sconsign* __pycache__] : []
    copy_tree("build/cpp", cache / "cpp", ignore)
    project
  end

  def clock
    Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end

  def build(root, label)
    puts label
    start = clock
    system(*DRIVER, "editor", "--timing", chdir: root, exception: true)
    puts format("Wall time %.1f ms", (clock - start) * 1000)
  end

  def output(*command, **options)
    text, status = Open3.capture2(*command.map(&:to_s), **options)
    raise "#{command.first} failed: #{text}" unless status.success?
    text.strip
  end

  def capture(*command, timeout:, env: {}, **options)
    Open3.popen2e(env, *command.map(&:to_s), **options) do |input, stream, process|
      input.close
      reader = Thread.new { stream.read }
      unless process.join(timeout)
        Process.kill("KILL", process.pid) rescue nil
        raise "Timeout after #{timeout}s running #{command}"
      end
      [reader.value, process.value]
    end
  end
end
