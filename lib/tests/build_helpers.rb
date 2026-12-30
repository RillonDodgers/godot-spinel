module BuildHelpers
  private

  def build(label)
    puts label
    start = clock
    Command.run(*Project::DRIVER, "editor", "--timing", chdir: root)
    puts format("Wall time %.1f ms", (clock - start) * 1000)
  end

  def game_cache(root)
    root / (RUBY_PLATFORM.include?("darwin") ? "build" : "demo/.godot/spinel")
  end

  def gameplay(project)
    RUBY_PLATFORM.include?("darwin") ? project / "addons/godot_spinel/libgame.dylib" : project / ".godot/spinel/libgame.so"
  end

  def bridge(project)
    addon = project / "addons/godot_spinel"
    addon / (RUBY_PLATFORM.include?("darwin") ? "libspinel.dylib" : "bin/linux-x86_64/libspinel.so")
  end

  def assert_matches_clean_build(script)
    files = %w[compiled.rb entry.rb scripts.inc game.c game.h].map { game_cache(root) / it }
    files += %w[export_rules.inc bindings.rb bindings.inc bindings.rbs spinel.rbs].map { root / "build" / it }
    incremental = files.to_h { |path| [path, path.binread] }
    assert_godot(root / "demo", "--script", script)
    Command.run(*Project::DRIVER, "clean", chdir: root)
    build("Clean comparison")
    incremental.each { |path, content| assert_equal content, path.binread, path.to_s }
    assert_godot(root / "demo", "--script", script)
  end
end
