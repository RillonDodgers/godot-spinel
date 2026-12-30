require "minitest/autorun"
require_relative "../../src/generate"
require_relative "../../lib/project"

class InventoryTest < Minitest::Test
  def test_inventory_is_relative_and_skips_hidden_trees_and_addons
    Project.temporary_project do |game|
      files = %w[actors/player.rb lib/nested/helper.rb .godot/spinel/entry.rb lib/.hidden/input.rb addons/lib.rb]
      files.each do |name|
        path = game / name
        path.dirname.mkpath
        path.write("")
      end
      assert_equal %w[actors/player.rb lib/nested/helper.rb], Spinel.ruby_files(game)
    end
  end

  def test_fixtures_do_not_overlap_demo
    fixtures = Project::FIXTURES.children.map(&:basename)
    assert_empty fixtures & Spinel.ruby_files("demo").map { Pathname(it).basename }
    assert_empty fixtures & Pathname("demo").children.map(&:basename)
  end
end
