require_relative "../project"

# Keep the build cache private to this runner. Tests that mutate the SDK,
# change profiles or exercise clean builds still use disposable projects.
module FocusedProject
  def self.prepare
    root = Pathname("build/test-scenes").expand_path
    root.mkpath
    lock = (root / "runner.lock").open("w")
    lock.flock(File::LOCK_EX)
    Minitest.after_run { lock.close }
    game = root / "demo"
    if game.directory?
      Project.stage_build(root)
      Project.copy_tree("demo", game, %w[.godot .export sdk bin libgame.* libspinel.*])
      Project.copy_tree(Project::FIXTURES, game)
      expected = ["demo", Project::FIXTURES].flat_map { Dir.glob("**/*.rb", base: it) }
      (Dir.glob("**/*.rb", base: game) - expected).each { |path| (game / path).delete unless path.start_with?("addons/") }
    else
      Project.copy_project(root, fixtures: true)
    end
    if (edit = ENV["SPINEL_TEST_EDIT"])
      path = game / "check_bindings.rb"
      path.write(path.read.gsub(/(?<=z_index = )17|(?<=z_index != )17/, (17 + Integer(edit)).to_s))
    end
    Command.run(*Project::DRIVER, "editor", "--timing", chdir: root)
    game
  end
end
