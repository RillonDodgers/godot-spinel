require "minitest/autorun"
require_relative "../project"
require_relative "godot_runner"

class IntegrationTest < Minitest::Test
  include Project

  def teardown
    FileUtils.remove_entry(@root) if @root
  end

  private

  def root
    @root ||= Pathname(Dir.mktmpdir)
  end

  def assert_godot(project, *args, **options)
    log, status = GodotRunner.new(project).capture(*args, **options)
    assert status.success?, log
    refute_includes log, "ERROR:", log
    assert_includes log, "PASS:", log
    puts log.lines.find { it.include?("PASS:") }
  end
end

$stdout.sync = true
