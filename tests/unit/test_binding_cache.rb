require "minitest/autorun"
require_relative "../../lib/build/bindings"
require_relative "../../lib/project"

class BindingCacheTest < Minitest::Test
  def test_current_index_returns_reserved_names_without_regenerating
    with_cached_bindings do
      assert_equal({ "Node" => ["ready"] }, Build::Bindings.generate)
    end
  end

  def test_failed_regeneration_discards_the_old_index
    with_cached_bindings do
      File.delete("build/export_rules.inc")
      assert_raises(JSON::ParserError) { Build::Bindings.generate }
      refute_path_exists "build/binding-names.json"
    end
  end

  private

  def with_cached_bindings
    Project.temporary_project do |root|
      Project.stage_build(root)
      Dir.chdir(root) do
        Dir.mkdir("build")
        # An invalid API makes any attempt to regenerate fail before compilation.
        File.write("build/extension_api.json", "{")
        Build::Bindings::OUTPUTS.each { FileUtils.touch(it) }
        index = "build/binding-names.json"
        File.write(index, JSON.generate(profile: Spinel.profile, reserved: { "Node" => ["ready"] }))
        FileUtils.touch(index, mtime: Time.now + 1)
        yield
      end
    end
  end
end
