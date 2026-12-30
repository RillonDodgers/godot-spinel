require_relative "../project"

# Keep the build cache private to this runner. Tests that mutate the SDK,
# exercise reload or require clean builds still use disposable projects.
module FocusedProject
  def self.prepare(matrix = nil)
    root = Pathname(matrix ? "build/test-nodes" : "build/test-scenes").expand_path
    root.mkpath
    lock = (root / "runner.lock").open("w")
    lock.flock(File::LOCK_EX)
    Minitest.after_run { lock.close }
    game = root / "demo"
    if game.directory?
      Project.stage_build(root)
      Project.copy_tree("demo", game, %w[.godot .export sdk bin libgame.* libspinel.*])
      Project.copy_tree(Project::FIXTURES, game)
    else
      Project.copy_project(root, fixtures: true)
    end
    refresh_inputs(game, root)
    (game / "all_nodes.rb").write(matrix.source) if matrix
    if (edit = ENV["SPINEL_TEST_EDIT"])
      path = game / "check_bindings.rb"
      path.write(path.read.gsub(/(?<=z_index = )17|(?<=z_index != )17/, (17 + Integer(edit)).to_s))
    end
    Command.run(*Project::DRIVER, "editor", "--timing", chdir: root)
    game
  end

  # Track only staged source files. Generated libraries and editor caches
  # belong to the builder and survive edits to the fixture project.
  def self.refresh_inputs(game, root)
    manifest = root / "staged.json"
    previous = manifest.file? ? JSON.load_file(manifest) : {}
    inputs = ["demo", Project::FIXTURES].flat_map do |src|
      Dir.glob("**/*", base: src).reject { it.start_with?("addons/") }.select { File.file?(File.join(src, it)) }
    end
    (previous.keys - inputs).each { |file| FileUtils.rm_f(game / file) }
    current = inputs.to_h { [it, (game / it).mtime.to_f] }
    manifest.write(JSON.generate(current))
  end
  private_class_method :refresh_inputs
end
