# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# Nabu::TierList: each source's index tier read off the split registry as
# text, for the search lanes — the same answer as the full parse.
class TierListTest < Minitest::Test
  REAL = File.expand_path("../config/sources", __dir__)

  def test_the_light_read_agrees_with_the_registry_on_the_real_tree
    registry = Nabu::SourceRegistry.load(REAL)
    list = Nabu::TierList.load(REAL)
    assert_equal registry.tier_slugs("print").sort, list.tier_slugs("print").sort
    refute_empty list.tier_slugs("print")
    registry.slugs.each do |slug|
      assert_equal registry[slug].tier || "core", list[slug].tier, slug
    end
    assert_nil list["no-such-source"]
  end

  def test_the_light_read_of_the_text_quality_agrees_with_the_registry
    registry = Nabu::SourceRegistry.load(REAL)
    list = Nabu::TierList.load(REAL)
    assert_equal registry.text_qualities, list.text_qualities
    assert_equal "raw-ocr", list.text_quality("wellcome")
    assert_equal "raw-ocr", list["wellcome"].text_quality
    assert_includes list.quality_filter(quality: "edited").fetch(:exclude_quality), "wellcome"
    assert_equal({}, list.quality_filter)
  end

  def test_a_one_file_registry_is_parsed
    Dir.mktmpdir do |dir|
      path = File.join(dir, "sources.yml")
      File.write(path, <<~YAML)
        books:
          adapter: TestAdapter
          tier: print
          tier_reason: "early-modern print: the books themselves"
          text_quality: raw-ocr
        poems:
          adapter: TestAdapter
      YAML
      list = Nabu::TierList.load(path)
      assert_equal ["books"], list.tier_slugs("print")
      assert_equal "core", list["poems"].tier
      assert_equal "raw-ocr", list.text_quality("books")
      assert_nil list.text_quality("poems")
    end
  end
end
