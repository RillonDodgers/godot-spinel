require "minitest/autorun"
require_relative "../../lib/command"

class CommandTest < Minitest::Test
  def test_run_raises_on_failure
    assert_raises(RuntimeError) { Command.run(RbConfig.ruby, "-e", "exit 3") }
  end

  def test_output_strips_whitespace
    assert_equal "value", Command.output(RbConfig.ruby, "-e", 'puts " value "')
  end

  def test_capture_preserves_diagnostics_and_status
    log, status = Command.capture(RbConfig.ruby, "-e", 'warn ENV.fetch("MESSAGE"); exit 4',
                                  env: { "MESSAGE" => "failed" }, timeout: 5)
    assert_equal "failed\n", log
    assert_equal 4, status.exitstatus
  end

  def test_capture_times_out
    error = assert_raises(RuntimeError) { Command.capture(RbConfig.ruby, "-e", "sleep 30", timeout: 0.1) }
    assert_match(/Timeout/, error.message)
  end
end
