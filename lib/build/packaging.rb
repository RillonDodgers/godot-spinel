require_relative "sdk"

module Build
  class Packaging
    WINDOWS_LICENSES = %w[libgcc/COPYING3 libgcc/COPYING.RUNTIME libwinpthread/COPYING
                          crt/COPYING.MinGW-w64-runtime.txt].freeze

    def initialize(platform, command: Command)
      @command = command
      @platform = platform
    end

    def output
      File.expand_path("build/godot-spinel-#{SDK::VERSION}-#{@platform.name}.zip")
    end

    def create_zip
      Dir.mktmpdir("package-", "build") do |stage|
        stage_addon("#{stage}/addons/godot_spinel")
        archive(stage)
        write_checksum
        puts output
      end
    end

    private

    def write_checksum
      checksum = Digest::SHA256.file(output).hexdigest
      File.write("#{output}.sha256", "#{checksum}  #{File.basename(output)}\n")
    end

    def stage_addon(addon)
      copy_addon_files(addon)
      stage_licenses(addon)
      write_config(addon)
      write_extension(addon)
    end

    def copy_addon_files(addon)
      files.each do |file|
        destination = "#{addon}/#{file}"
        FileUtils.mkdir_p(File.dirname(destination))
        FileUtils.cp("#{Addon::ROOT}/#{file}", destination)
      end
      FileUtils.cp("docs/addon.md", "#{addon}/README.md")
    end

    def stage_licenses(addon)
      FileUtils.cp(%w[LICENSE THIRD_PARTY_NOTICES.md], addon)
      append_licenses(addon) if @platform.host == "windows"
    end

    def files
      ["plugin.gd", "plugin.gd.uid", "spinel.gdextension.uid", @platform.bridge,
       "sdk/.gdignore", "sdk/manifest.json", *SDK.files(@platform.host).keys.map { "sdk/#{it}" }]
    end

    def archive(stage)
      zip = File.expand_path("addon.zip", stage)
      if @platform.host == "windows"
        @command.run("tar.exe", "-a", "-cf", zip, "addons", chdir: stage)
      else
        @command.run("zip", "-q", "-X", "-r", zip, "addons", chdir: stage)
      end
      File.rename(zip, output)
    end

    def write_config(addon)
      File.write("#{addon}/plugin.cfg", <<~CFG)
        [plugin]
        name="Spinel Build"
        description="Compile Ruby before Play. Exports are unsupported."
        author="godot-spinel"
        version="#{SDK::VERSION}"
        script="plugin.gd"
      CFG
    end

    def write_extension(addon)
      File.write("#{addon}/spinel.gdextension", <<~CFG)
        [configuration]
        entry_symbol = "spinel_entry"
        compatibility_minimum = "4.8"
        compatibility_maximum = "4.8"
        [libraries]
        #{@platform.host}.editor.#{@platform.arch} = "res://addons/godot_spinel/#{@platform.bridge}"
      CFG
    end

    def gcc_licenses
      gcc = ENV.fetch("PATH").split(";").map { File.join(it, "gcc.exe") }.find { File.file?(it) }
      File.expand_path("../share/licenses", File.dirname(gcc))
    end

    def append_licenses(addon)
      licenses = gcc_licenses
      File.open("#{addon}/THIRD_PARTY_NOTICES.md", "a") do |notices|
        WINDOWS_LICENSES.each do |file|
          notices.puts "\n## #{file}\n\n```text", File.read("#{licenses}/#{file}"), "```"
        end
      end
    end
  end
end
