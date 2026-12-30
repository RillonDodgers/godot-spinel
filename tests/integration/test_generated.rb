require_relative "../../lib/tests/integration_test"
require_relative "../../lib/tests/node_assertions"
require_relative "../../lib/tests/focused_project"

class GeneratedTest < IntegrationTest
  def test_generated_nodes
    matrix = NodeAssertions.new(JSON.load_file("build/extension_api.json"),
                                node: ENV["SPINEL_NODE"], family: ENV["SPINEL_FAMILY"])
    project = FocusedProject.prepare(matrix)
    matrix.verify(assert_godot(project, "--script", "all_nodes.rb"))
  end
end
