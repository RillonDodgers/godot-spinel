require_relative "../../lib/tests/integration_test"
require_relative "../../lib/tests/build_helpers"
require_relative "../../lib/tests/node_assertions"

class FamiliesTest < IntegrationTest
  include BuildHelpers

  def test_node_matrix_and_removal_of_unused_calls
    @project = copy_project(root, fixtures: true)
    @cache = root / "build"
    Dir["tests/families/*"].each { |source| FileUtils.cp(source, @project) }
    matrix = NodeAssertions.new(JSON.load_file(@cache / "extension_api.json"))
    (@project / "all_nodes.rb").write(matrix.source)
    build("Generated nodes")
    compiled = game_cache(root) / "compiled.rb"
    assert_includes compiled.read, "def force_raycast_update"
    matrix.verify(assert_godot(@project, "--script", "all_nodes.rb"))
    assert_godot(@project, "--script", "check.gd")
    files = %w[bindings.rb bindings.rbs bindings.inc wrappers.json].map { @cache / it }
    stamps = files.to_h { [it, it.mtime] }
    FileUtils.rm_f(%w[all_nodes.rb probe.rb expanded.rb probe.tscn check.gd].map { @project / it })
    build("Remove unused calls")
    refute_includes compiled.read, "def force_raycast_update"
    stamps.each { |path, stamp| assert_equal stamp, path.mtime, path.to_s }
    assert_matches_clean_build("check_bindings.rb")
  end
end
