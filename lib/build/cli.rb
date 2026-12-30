require_relative "../../src/build_native"

module Build
  class CLI
    MODES = %w[optimized editor watch release coverage package clean].freeze

    class << self
      def run(args, root:)
        mode = parse(args.dup)
        return unless mode

        Dir.chdir(root) { with_build_lock { yield mode } }
      rescue ArgumentError, RuntimeError => error
        abort error.message
      end

      private

      def parse(args)
        Spinel.timing = args.delete("--timing")
        if args.intersect?(%w[-h --help])
          puts "Usage: ruby build.rb [#{MODES.join("|")}] [--timing]"
          return
        end

        mode = args.first || "optimized"
        return mode if args.size <= 1 && MODES.include?(mode)

        warn "invalid choice: #{args.join(" ")} (choose from #{MODES.join(", ")})"
        exit 2
      end

      def with_build_lock
        FileUtils.mkdir_p("build")
        File.open("build/build.lock", "w") do |lock|
          lock.flock(File::LOCK_EX)
          yield
        end
      end
    end
  end
end
