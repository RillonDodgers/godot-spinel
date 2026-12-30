require "tmpdir"
require_relative "../command"

module Build
  class GodotCpp
    CPP = "build/cpp"
    REVISION = "7d69bf214ce5f4bd2a75ce9047f606bdd536e679"
    ACTIVE_PROFILE = "#{CPP}/.active-profile"

    def self.build(host, arch, release:, options: [])
      new(host, arch, release:, options:).build
    end

    def initialize(host, arch, release:, options:)
      @arch = arch
      @target = release ? "template_release" : "template_debug"
      @archive = "#{CPP}/bin/libgodot-cpp.#{host}.#{@target}.#{arch}.a"
      @profile = File.expand_path("build/profile.json")
      @options = host == "windows" ? [*options, "use_mingw=yes"] : options
    end

    def build
      fetch unless File.exist?(CPP)
      verify_revision
      return @archive if current?

      FileUtils.rm_f(ACTIVE_PROFILE)
      compile
      stamps.each { FileUtils.cp(@profile, it) }
      @archive
    end

    private

    # Debug and release archives share generated headers.
    def stamps
      ["#{@archive}.profile", ACTIVE_PROFILE]
    end

    def current?
      File.exist?(@archive) && stamps.all? { File.exist?(it) && FileUtils.compare_file(it, @profile) }
    end

    def compile
      Command.run("mise", "x", "uv@0.14.0", "--", "uvx", "--from", "scons==4.11.1", "scons", "-j8",
                  *@options, "arch=#{@arch}", "api_version=4.8", "build_profile=#{@profile}", "target=#{@target}",
                  chdir: CPP)
    end

    def fetch
      Dir.mktmpdir(nil, "build") do |temp|
        source = File.join(temp, "cpp")
        Dir.mkdir(source)
        if Command.which("gh")
          download_archive(source, File.join(temp, "cpp.tar.gz"))
        else
          checkout_revision(source)
        end
        File.rename(source, CPP)
      end
    end

    def download_archive(source, archive)
      Command.run("gh", "api", "repos/godotengine/godot-cpp/tarball/#{REVISION}", out: archive)
      Command.run("tar", "-xzf", archive, "--strip-components=1", "-C", source)
      File.write("#{source}/.revision", REVISION)
    end

    def checkout_revision(source)
      Command.run("git", "init", "-q", source)
      Command.run("git", "fetch", "--depth=1", "https://github.com/godotengine/godot-cpp.git", REVISION, chdir: source)
      Command.run("git", "checkout", "-q", "--detach", "FETCH_HEAD", chdir: source)
    end

    def verify_revision
      abort "Expected godot-cpp #{REVISION} in #{CPP}" unless current_revision == REVISION
    end

    def current_revision
      return Command.output("git", "rev-parse", "HEAD", chdir: CPP) if File.exist?("#{CPP}/.git")
      File.read("#{CPP}/.revision").strip
    end
  end
end
