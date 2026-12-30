require_relative "../../src/generate"
require_relative "../command"

module Build
  class GodotAPI
    FILE = "build/extension_api.json"

    def self.prepare
      return if File.size?(FILE) && File.mtime("mise.toml") <= File.mtime(FILE)
      Command.run("mise", "exec", "--", "godot", "--headless", "--dump-extension-api", chdir: "build")
    end

    def self.report_coverage
      require_relative "../../src/api_coverage"
      summary, report = Spinel.coverage(JSON.load_file(FILE))
      Spinel.update("build/coverage.txt", report)
      puts summary, "Full report in build/coverage.txt"
    end
  end
end
