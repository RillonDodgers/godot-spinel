require "fileutils"
require_relative "../command"

module Build
  class Runtime
    DIRECTORY = "build/runtime"
    PIC = "#{DIRECTORY}/lib/libspinel_rt_pic.a"

    class << self
      def build(host)
        return if File.exist?(PIC)

        stage_sources(source_directory)
        Command.run(host == "macos" ? "gmake" : "make", "-j4", "lib/libspinel_rt_pic.a", chdir: DIRECTORY)
      end

      private

      def source_directory
        source = ENV["SPINEL_SRC"]
        if source.to_s.empty?
          downloads = File.expand_path("~/Downloads/spinel-2026.12.22.1")
          source = File.directory?(downloads) ? downloads : "../spinel"
        end
        return source if File.file?("#{source}/Makefile")

        abort "Set SPINEL_SRC to the Spinel 2026.12.22.1 source directory."
      end

      def stage_sources(source)
        files = %w[Makefile mk lib tools src].map { File.join(source, it) }
        FileUtils.mkdir_p(DIRECTORY)
        Command.run("cp", "-a", *files, *Dir["#{source}/*.mk"], DIRECTORY)
      end
    end
  end
end
