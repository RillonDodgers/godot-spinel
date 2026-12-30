require "minitest/autorun"
require_relative "../../lib/build/packaging"

class PackagingTest < Minitest::Test
  MAC = Spinel::Platform.new("macos", "arm64", "dylib")
  LINUX = Spinel::Platform.new("linux", "x86_64", "so")
  WINDOWS = Spinel::Platform.new("windows", "x86_64", "dll")

  COMMON = {
    "build.rb" => "src/sdk.rb",
    "ruby/build_native.rb" => "src/build_native.rb",
    "ruby/generate.rb" => "src/generate.rb",
    "ruby/runtime_source.rb" => "src/runtime_source.rb",
    "ruby/variants.rb" => "src/variants.rb",
    "ruby/exports.rb" => "src/exports.rb",
    "ruby/game.rb" => "src/game.rb",
    "bindings/bindings.rbs" => "build/bindings.rbs",
    "bindings/spinel.rbs" => "build/spinel.rbs",
    "bindings/wrappers.json" => "build/wrappers.json",
    "bindings/binding-names.json" => "build/binding-names.json",
    "bindings/fingerprint.h" => "build/fingerprint.h",
    "native/module.cpp" => "src/module.cpp",
    "native/scripts.h" => "src/scripts.h",
    "native/runtime.c" => "src/runtime.c",
    "native/game.map" => "src/game.map",
  }
  UNIX_SDK = COMMON.merge(
    "native/libspinel_rt_pic.a" => "build/runtime/lib/libspinel_rt_pic.a",
    "native/module_gc.o" => "build/module_gc.o",
  )
  WINDOWS_SDK = COMMON.merge(
    "native/libspinel.dll.a" => "build/libspinel.dll.a",
    "native/module_gc.c" => "src/module_gc.c",
  )
  LICENSES = %w[libgcc/COPYING3 libgcc/COPYING.RUNTIME libwinpthread/COPYING crt/COPYING.MinGW-w64-runtime.txt]

  def test_mac_sdk_file_order_and_sources
    assert_equal UNIX_SDK.to_a, Build::SDK.files("macos").to_a
  end

  def test_linux_sdk_file_order_and_sources
    assert_equal UNIX_SDK.to_a, Build::SDK.files("linux").to_a
  end

  def test_windows_sdk_file_order_and_sources
    assert_equal WINDOWS_SDK.to_a, Build::SDK.files("windows").to_a
  end

  def test_mac_config
    assert_package_config MAC, "macos-arm64/libspinel.dylib"
  end

  def test_linux_config
    assert_package_config LINUX, "linux-x86_64/libspinel.so"
  end

  def test_windows_config
    assert_package_config WINDOWS, "windows-x86_64/libspinel.dll"
  end

  def test_staging_copies_licenses_and_omits_game_and_build_outputs
    with_staged_addon(LINUX) do |dir|
      %w[LICENSE THIRD_PARTY_NOTICES.md plugin.gd sdk/.gdignore sdk/manifest.json sdk/build.rb].each do |name|
        assert_path_exists "#{dir}/#{name}"
      end
      assert_equal "docs/addon.md", File.read("#{dir}/README.md")
      %w[libgame.so scene.tscn sdk/extension_api.json sdk/native/ruby.o].each do |name|
        refute_path_exists "#{dir}/#{name}"
      end
    end
  end

  def test_windows_appends_compiler_and_runtime_notices
    with_staged_addon(WINDOWS) do |dir|
      notices = File.read("#{dir}/THIRD_PARTY_NOTICES.md")
      assert notices.start_with?(File.read("THIRD_PARTY_NOTICES.md"))
      LICENSES.each { assert_includes notices, "share/licenses/#{it}" }
    end
  end

  def test_checksum_uses_archive_basename_and_two_spaces
    with_staged_addon(MAC) do |_, output|
      expected = "#{Digest::SHA256.hexdigest("abc")}  #{File.basename(output)}\n"
      assert_equal expected, File.read("#{output}.sha256")
    end
  end

  private

  # Keep the actual staging and checksum steps, substituting only zip or tar.
  module FakeArchiver
    def self.run(*args, chdir:)
      archive, source = args.last(2)
      FileUtils.cp_r(File.join(chdir, source), "staged")
      File.binwrite(archive, "abc")
    end
  end

  def assert_package_config(platform, library)
    with_staged_addon(platform) do |dir, output|
      assert_includes File.read("#{dir}/plugin.cfg"), %Q[version="#{Build::SDK::VERSION}"]
      entries = File.readlines("#{dir}/spinel.gdextension", chomp: true).grep(/\.editor\./)
      expected = %Q[#{platform.host}.editor.#{platform.arch} = "res://addons/godot_spinel/bin/#{library}"]
      assert_equal [expected], entries
      assert_equal "godot-spinel-#{Build::SDK::VERSION}-#{platform.name}.zip", File.basename(output)
    end
  end

  def with_staged_addon(platform)
    original_path = ENV["PATH"]
    Dir.mktmpdir do |dir|
      Dir.chdir(dir) do
        create_package_sources(platform)
        install_windows_licenses if platform == WINDOWS
        package = Build::Packaging.new(platform, command: FakeArchiver)
        capture_io { package.create_zip }
        yield "staged/godot_spinel", package.output
      end
    end
  ensure
    ENV["PATH"] = original_path
  end

  def create_package_sources(platform)
    Dir.mkdir("build")
    %w[docs/addon.md LICENSE THIRD_PARTY_NOTICES.md].each { write_file(it) }
    files = %w[plugin.gd plugin.gd.uid spinel.gdextension.uid sdk/.gdignore sdk/manifest.json]
    files += %w[libgame.so scene.tscn sdk/extension_api.json sdk/native/ruby.o]
    files << platform.bridge
    sdk = platform == WINDOWS ? WINDOWS_SDK : UNIX_SDK
    files.concat(sdk.keys.map { "sdk/#{it}" })
    files.each { write_file("demo/addons/godot_spinel/#{it}") }
  end

  def install_windows_licenses
    write_file("bin/gcc.exe")
    LICENSES.each { write_file("share/licenses/#{it}") }
    ENV["PATH"] = File.expand_path("bin")
  end

  def write_file(path)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, path)
  end
end
