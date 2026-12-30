require_relative "../../lib/tests/integration_test"
require_relative "../../lib/tests/build_helpers"

class FamiliesTest < IntegrationTest
  include BuildHelpers

  OPTIONAL_BINDINGS = {
    "profile.json" => "ProgressBar",
    "bindings.rb" => "get_progress_bar",
    "bindings.rbs" => "get_progress_bar",
    "bindings.inc" => "gs_progressbar_",
    "export_rules.inc" => "get_progress_bar",
  }

  def test_removing_optional_families_matches_clean_build
    original = ENV["SPINEL_PROFILE"]
    ENV["SPINEL_PROFILE"] ||= "probe"
    @project = copy_project(root, fixtures: true)
    @cache = root / "build"

    install_probe
    build(ENV["SPINEL_PROFILE"])
    Command.run(RbConfig.ruby, File.join(__dir__, "test_rbs.rb"), chdir: root)
    assert_godot(@project, "--script", "check.gd")
    OPTIONAL_BINDINGS.each { |name, key| assert_includes (@cache / name).read, key, name }

    FileUtils.rm_f(%w[probe.rb expanded.rb probe.tscn check.gd].map { @project / it })
    ENV["SPINEL_PROFILE"] = "demo"
    build("Remove optional families")
    OPTIONAL_BINDINGS.each { |name, key| refute_includes (@cache / name).read, key, name }
    assert_matches_clean_build("check_bindings.rb")
    assert_unchanged_build
  ensure
    ENV["SPINEL_PROFILE"] = original
  end

  private

  def install_probe
    # The intermediate selection exists only in this disposable copy.
    (root / "src/selection.rb").open("a") { it.puts 'Spinel::PROFILES["probe"] = %w[meters geometry]' }
    Dir["tests/families/*"].each do |source|
      next if File.basename(source) == "expanded.rb" && ENV["SPINEL_PROFILE"] != "expanded"
      FileUtils.cp(source, @project)
    end
  end

  def assert_unchanged_build
    files = OPTIONAL_BINDINGS.keys.map { @cache / it }
    files += [@cache / "binding-names.json", game_cache(root) / "flags", bridge(@project), gameplay(@project)]
    files += @cache.glob("*.o") + @cache.glob("cpp/bin/*.a") + game_cache(root).glob("*.o")
    stamps = files.to_h { [it, it.mtime] }
    build("Unchanged demo")
    stamps.each { |path, stamp| assert_equal stamp, path.mtime, path.to_s }
  end
end
