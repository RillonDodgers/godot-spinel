module Spinel
  def package(host)
    platform = "#{host}-x86_64"
    library = "bin/#{platform}/libspinel." + (host == "windows" ? "dll" : "so")
    output = File.expand_path("build/godot-spinel-#{VERSION}-#{platform}.zip")
    Dir.mktmpdir("package-", "build") do |stage|
      addon = "#{stage}/addons/godot_spinel"
      files = ["plugin.gd", "plugin.gd.uid", "spinel.gdextension.uid", library,
               "sdk/.gdignore", "sdk/manifest.json", *sdk_files(host).keys.map { "sdk/#{it}" }]
      files.each do |file|
        FileUtils.mkdir_p(File.dirname("#{addon}/#{file}"))
        FileUtils.cp("#{ADDON}/#{file}", "#{addon}/#{file}")
      end
      FileUtils.cp("docs/addon.md", "#{addon}/README.md")
      FileUtils.cp(%w[LICENSE THIRD_PARTY_NOTICES.md], addon)
      if host == "windows"
        gcc = ENV.fetch("PATH").split(";").map { File.join(it, "gcc.exe") }.find { File.file?(it) }
        licenses = File.expand_path("../share/licenses", File.dirname(gcc))
        %w[libgcc/COPYING3 libgcc/COPYING.RUNTIME libwinpthread/COPYING crt/COPYING.MinGW-w64-runtime.txt].each do |file|
          File.open("#{addon}/THIRD_PARTY_NOTICES.md", "a") { it.puts "\n## #{file}\n\n```text", File.read("#{licenses}/#{file}"), "```" }
        end
      end
      File.write("#{addon}/plugin.cfg", <<~CFG)
        [plugin]
        name="Spinel Build"
        description="Compile Ruby before Play. Exports are unsupported."
        author="godot-spinel"
        version="#{VERSION}"
        script="plugin.gd"
      CFG
      File.write("#{addon}/spinel.gdextension", <<~CFG)
        [configuration]
        entry_symbol = "spinel_entry"
        compatibility_minimum = "4.8"
        compatibility_maximum = "4.8"
        [libraries]
        #{host}.editor.x86_64 = "res://addons/godot_spinel/#{library}"
      CFG
      zip = File.expand_path("addon.zip", stage)
      if host == "windows"
        run("tar.exe", "-a", "-cf", zip, "addons", chdir: stage)
      else
        run("zip", "-q", "-X", "-r", zip, "addons", chdir: stage)
      end
      File.rename(zip, output)
      File.write(output + ".sha256", "#{Digest::SHA256.file(output).hexdigest}  #{File.basename(output)}\n")
      puts output
    end
  end
end
