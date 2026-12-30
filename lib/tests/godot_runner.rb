require_relative "../command"

class GodotRunner
  def initialize(project)
    @project = project
  end

  def import
    Command.run("mise", "exec", "--", "godot", "--headless", "--path", @project.to_s, "--import")
  end

  def capture(*args, fps: 60, display: false)
    driver = display ? %w[--resolution 160x100] : ["--headless"]
    Command.capture("mise", "exec", "--", "godot", *driver, "--path", @project,
                    "--fixed-fps", fps.to_s, "--quit-after", "1800", *args, timeout: 60)
  end
end
