require "minitest/autorun"
require_relative "../../lib/editor_session"
require_relative "../../lib/project"

class EditorSessionTest < Minitest::Test
  def test_failure_stops_and_reaps_the_editor
    Project.temporary_project do |project|
      state = project / ".godot"
      state.mkdir
      log = project / "editor.log"
      observer = 'sleep 0.01 until File.exist?(ARGV.first); puts "stopped"'
      command = [RbConfig.ruby, "-e", observer, (state / "stop").to_s]
      editor = EditorSession.new(project, log:, command:)

      error = assert_raises(RuntimeError) { editor.run { raise "failed edit" } }

      assert_equal "failed edit", error.message
      refute editor.alive?
      assert_equal "stopped", log.read.strip
    end
  end
end
