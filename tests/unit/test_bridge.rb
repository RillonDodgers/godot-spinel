require "minitest/autorun"
require_relative "../../lib/build/bridge"
require_relative "../../lib/project"

class BridgeTest < Minitest::Test
  FLAGS = %w[-std=c++17 -O2 -fPIC -fvisibility=hidden
             -Ibuild/cpp/gen/include -Ibuild/cpp/include -Ibuild/cpp/gdextension -Ibuild]
  DEBUG = %w[-DDEBUG_ENABLED -DDEBUG_METHODS_ENABLED]
  STANDALONE = "-DSPINEL_STANDALONE"

  def test_mac_editor
    assert_compilation "macos", "editor", "ruby.o", DEBUG
  end

  def test_mac_package_uses_a_separate_object
    assert_compilation "macos", "package", "ruby-package.o", [*DEBUG, "-DSPINEL_PACKAGED"]
  end

  def test_linux_package_uses_the_development_object
    assert_compilation "linux", "package", "ruby.o", DEBUG
  end

  def test_windows_editor_disables_live_reload
    assert_compilation "windows", "editor", "ruby.o", [*DEBUG, STANDALONE]
  end

  def test_windows_package_keeps_debug_definitions
    assert_compilation "windows", "package", "ruby.o", [*DEBUG, STANDALONE]
  end

  def test_mac_release
    assert_compilation "macos", "release", "ruby-release.o", [STANDALONE]
  end

  def test_ios_release_preserves_cross_compiler_arguments
    target = %w[-target arm64-apple-ios16.0 -DSPINEL_STATIC_GAME]
    assert_compilation "ios", "release", "ruby-release.o", [STANDALONE], compiler_args: target
  end

  private

  # Write the argv the real compile unit passes to the compiler in place of an object.
  def assert_compilation(host, mode, object, defines, compiler_args: [])
    recorder = 'File.write(ARGV.last, ARGV.join("\n"))'
    compiler = [RbConfig.ruby, "-e", recorder, "--", *compiler_args]
    Project.temporary_project do |root|
      Dir.chdir(root) do
        Dir.mkdir("build")
        path = Build::Bridge.compile("godot-cpp.a", host:, mode:, compiler:)
        assert_equal "build/#{object}", path
        arguments = File.readlines(path, chomp: true)
        assert_equal [*compiler_args, *FLAGS, *defines, "-c", "src/ruby.cpp", "-o", "#{path}.tmp"], arguments
      end
    end
  end
end
