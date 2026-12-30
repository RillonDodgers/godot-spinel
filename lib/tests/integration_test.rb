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
    refute_match(/Ruby (?:initialization )?error /, log, log)
    assert_includes log, "PASS:", log
    puts log.lines.grep(/^(?:PASS|SKIP):/)
    log
  end
end

$stdout.sync = true
