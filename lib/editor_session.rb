require "fileutils"

# The observer plugin watches for a stop file so Play can shut down with the editor.
class EditorSession
  def initialize(project, log:, env: {}, command: %w[mise exec -- godot])
    @project = project
    @log = log
    @env = env
    @command = command
  end

  def run
    pid = spawn(@env, *@command, "--headless", "--editor", "--path", @project.to_s,
                out: @log.to_s, err: [:child, :out])
    @process = Process.detach(pid)
    begin
      yield
    ensure
      stop
    end
    @process.value
  end

  def alive?
    @process.alive?
  end

  private

  def stop
    state = @project / ".godot"
    FileUtils.touch(state / "stop") if state.directory?
    return if @process.join(10)

    begin
      Process.kill("KILL", @process.pid)
    rescue Errno::ESRCH
      # The editor exited just as the timeout elapsed.
    end
    @process.join
  end
end
