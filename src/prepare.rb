require_relative "bindings"
require_relative "exports"

module Spinel
  BINDING_OUTPUTS = %w[binding-names.json profile.json bindings.rbs spinel.rbs bindings.inc bindings.rb
                       wrappers.json bindings-skipped.txt export_rules.inc fingerprint.h].map { "build/#{it}" }

  def binding_metadata
    cache = BINDING_OUTPUTS.first
    inputs = %w[src/selection.rb src/candidates.rb build/extension_api.json src/bindings.rb src/binding_rbs.rb
                src/exports.rb .rufo .clang-format mise.toml] + [__FILE__]
    if BINDING_OUTPUTS.all? { File.exist?(it) } && inputs.all? { File.mtime(it) < File.mtime(cache) }
      data = JSON.load_file(cache)
      return data.fetch("reserved") if data["profile"] == profile
    end
    # Publish the index last so interrupted profile switches cannot reuse mixed files.
    FileUtils.rm_f(cache)
    reserved = generate_bindings(&method(:update)).transform_values { (RESERVED | it).sort }
    rules = ["static const char *export_pattern = #{DECLARATION.to_json};",
             "static const struct { const char *base, *names; } export_reserved[] = {"]
    reserved.each do |base, names|
      rules << %Q[    {"#{base}", #{" #{names.join(" ")} ".to_json} },]
    end
    update("build/export_rules.inc", rules.push("};", "").join("\n"))
    index = JSON.generate(profile: profile, reserved: reserved)
    digest = Digest::SHA256.new << index
    %w[bindings.inc export_rules.inc wrappers.json spinel.rbs].each { digest << File.read("build/#{it}") }
    update("build/fingerprint.h", %Q[#define SPINEL_BINDINGS "#{digest.hexdigest}"\n])
    File.write(cache, index)
    reserved
  end

  BRIDGE_FLAGS = %w[-std=c++17 -O2 -fPIC -fvisibility=hidden -Ibuild/cpp/gen/include -Ibuild/cpp/include -Ibuild/cpp/gdextension -Ibuild]
  PIC = "build/runtime/lib/libspinel_rt_pic.a"

  def compile_bridge(archive, release, cxx, packaged_mac: false)
    object = release ? "build/ruby-release.o" : "build/ruby.o"
    defines = release ? %w[-DSPINEL_STANDALONE] : %w[-DDEBUG_ENABLED -DDEBUG_METHODS_ENABLED]
    if packaged_mac
      object = "build/ruby-package.o"
      defines << "-DSPINEL_PACKAGED"
    end
    defines << "-DSPINEL_STANDALONE" if Gem.win_platform?
    CompileUnit.new(object, "src/ruby.cpp", cxx + BRIDGE_FLAGS + defines,
                    "src/scripts.h", "build/fingerprint.h", "build/bindings.inc", "build/export_rules.inc", archive, __FILE__).compile
    object
  end

  def build_bridge(archive, host, target, mode)
    cxx = host == "macos" ? "c++" : "g++"
    packaged_mac = host == "macos" && mode == "package"
    object = compile_bridge(archive, mode == "release", [cxx], packaged_mac:)
    name = File.basename(target)
    import = "build/libspinel.dll.a"
    return unless stale?(target, object, archive) || (host == "windows" && !File.exist?(import))
    abort "Spinel bridge changed. Rebuild and restart Godot." if mode == "watch"
    flags = case host
            when "windows" then %W[-shared -static -Wl,--out-implib,#{import}.tmp]
            when "linux" then %W[-shared -Wl,-z,defs -Wl,-soname,#{name} -ldl]
            when "macos"
              # Standalone and development dylibs are siblings. Packaged gameplay
              # loads its dependency relative to the .godot/spinel cache instead.
              path = packaged_mac ? "../../addons/godot_spinel/#{Platform.current.bridge}" : name
              ["-dynamiclib", "-install_name", "@loader_path/#{path}"]
            end
    run(cxx, object, archive, *flags, "-o", "build/#{name}")
    File.rename("build/#{name}", target)
    File.rename(import + ".tmp", import) if host == "windows"
  end

  def sdk_files(host)
    files = {"build.rb" => "src/sdk.rb"}
    %w[build_native.rb generate.rb exports.rb game.rb].each { files["ruby/#{it}"] = "src/#{it}" }
    %w[bindings.rbs spinel.rbs wrappers.json binding-names.json fingerprint.h].each { files["bindings/#{it}"] = "build/#{it}" }
    %w[module.cpp scripts.h runtime.c game.map].each { files["native/#{it}"] = "src/#{it}" }
    if host == "windows"
      files["native/libspinel.dll.a"] = "build/libspinel.dll.a"
      files["native/module_gc.c"] = "src/module_gc.c"
    else
      files["native/libspinel_rt_pic.a"] = PIC
      files["native/module_gc.o"] = "build/module_gc.o"
    end
    files
  end

  VERSION = "0.1.0-preview.1"

  def manifest(host)
    {
      version: VERSION, platform: Platform.current.name, godot: "4.8-stable",
      ruby: "4.1.0", spinel: "2026.12.22.1", profile: profile,
      game_abi: Integer(File.read("src/scripts.h")[/GAME_ABI = (\d+)/, 1]),
      fingerprint: File.read("build/fingerprint.h")[/[a-f0-9]{64}/],
      compiler: Open3.capture2(host == "macos" ? "cc" : "gcc", "--version").first.lines.first.strip,
      sdk: Digest::SHA256.hexdigest(sdk_files(host).values.map { Digest::SHA256.file(it).hexdigest }.join),
    }
  end

  def install_sdk(host, sdk)
    unless host == "windows"
      # Upstream make install omits sp_gc.c and the PIC archive.
      flags = %w[cc -O2 -ffp-contract=off -fPIC -Ibuild/runtime/lib -Ibuild/runtime/lib/regexp -Ibuild/runtime/lib/regexp/shim]
      CompileUnit.new("build/module_gc.o", "src/module_gc.c", flags, "build/runtime/lib/sp_gc.c", PIC).compile
    end
    FileUtils.mkdir_p(sdk)
    update("#{sdk}/.gdignore", "")
    sdk_files(host).each do |name, source|
      dest = "#{sdk}/#{name}"
      FileUtils.mkdir_p(File.dirname(dest))
      FileUtils.cp(source, dest) unless File.file?(dest) && FileUtils.compare_file(source, dest)
    end
    update("#{sdk}/manifest.json", JSON.pretty_generate(manifest(host)) + "\n")
  end

  def apple_game(target, mode)
    NativeBuild.new(project: "../demo", bindings: ".", support: "../src", native: "../src",
                    runtime: "runtime/lib", archive: "runtime/lib/libspinel_rt_pic.a",
                    host: File.join(File.dirname(target), "libspinel.dylib"), target:, mode:)
  end
end
