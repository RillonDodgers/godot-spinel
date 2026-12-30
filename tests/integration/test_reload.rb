require_relative "../../lib/tests/integration_test"
require_relative "../../lib/tests/build_helpers"

class ReloadTest < IntegrationTest
  include BuildHelpers

  def setup
    super
    @project = copy_project(root, fixtures: true)
    @addon = @project / "addons/godot_spinel"
    @library = gameplay(@project)
    @host = bridge(@project)
  end

  def test_gameplay_swap_rejects_incompatible_libraries
    stage_game_versions
    compile_fixture("cc", "wrong_abi.cpp", ".invalid")
    compile_fixture("c++", "wrong_profile.cpp", ".mismatch", @host.to_s)

    GodotRunner.new(@project).import
    assert_godot(@project, "--script", File.expand_path("tests/reload/swap.gd"))
    assert_empty @library.dirname.glob(".spinel-*")
  end

  private

  def stage_game_versions
    build("Original platformer")
    stamp = @host.mtime
    FileUtils.cp(@library, @addon / ".original")

    player = @project / "platform_player.rb"
    original = player.read
    player.write(original.gsub("* speed", "* speed * 2.0").gsub("360.0", "400.0"))
    build("Changed movement and default speed")
    assert_equal stamp, @host.mtime

    @library.rename(@addon / ".changed")
    player.write(original)
    FileUtils.cp(@addon / ".original", @library)
  end

  def compile_fixture(compiler, source, output, *dependencies)
    format = RUBY_PLATFORM.include?("darwin") ? "-dynamiclib" : "-shared"
    Command.run(compiler, format, "-fPIC", "-std=c++17", "-Isrc",
                "tests/reload/#{source}", *dependencies, "-o", (@addon / output).to_s)
  end
end
