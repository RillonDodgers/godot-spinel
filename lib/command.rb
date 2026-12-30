require "open3"

module Command
  def self.which(executable)
    ENV.fetch("PATH").split(File::PATH_SEPARATOR).each do |directory|
      path = File.join(directory, executable)
      return path if File.executable?(path)
    end
    nil
  end

  def self.run(*args, **options)
    system(*args, **options, exception: true)
  end

  def self.output(*args, **options)
    text, status = Open3.capture2(*args.map(&:to_s), **options)
    raise "#{args.first} failed: #{text}" unless status.success?
    text.strip
  end

  # Some callers deliberately exercise failures and need both the log and status.
  def self.capture(*args, timeout:, env: {}, **options)
    Open3.popen2e(env, *args.map(&:to_s), **options) do |input, stream, process|
      input.close
      reader = Thread.new { stream.read }
      unless process.join(timeout)
        begin
          Process.kill("KILL", process.pid)
        rescue Errno::ESRCH
          # Process exited between the timeout and the signal.
        end
        reader.kill
        raise "Timeout after #{timeout}s running #{args.first}"
      end
      [reader.value, process.value]
    end
  end
end
