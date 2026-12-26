# frozen_string_literal: true

require "test_helper"

module Adapters
  # The Khitan small-script wikitext reader, on the real fixture pages.
  class KhitanWikisourceParserTest < Minitest::Test
    FIXTURES = Nabu::TestSupport.fixtures("zkt-wikisource")

    def lines(pageid)
      wikitext = JSON.parse(File.read(File.join(FIXTURES, "pages", "#{pageid}.json"))).fetch("wikitext")
      Nabu::Adapters::KhitanWikisourceParser.new.parse(wikitext)
    end

    def test_a_column_comment_numbers_the_template_after_it
      pagoda = lines(327_889)
      assert_equal %w[1 2 3 4], pagoda.map(&:column)
      assert_equal "𘯂 𘲲𘮾𘲆𘯶𘲵 𘲡𘲆𘮒 𘮶 𘲲𘮾𘲆𘳕𘱤 𘰝 𘮽𘲙", pagoda.first.text
      assert(pagoda.all? { |line| line.language == "zkt" })
    end

    def test_columns_without_comments_stay_unnumbered
      mirror = lines(288_001)
      assert_equal 7, mirror.size
      assert(mirror.all? { |line| line.column.nil? && line.label.nil? })
    end

    def test_plain_lines_are_chinese_and_tags_drop
      langjun = lines(287_389)
      chinese = langjun.select { |line| line.language == "lzh" }
      assert_equal ["Seal script heading", "Chinese text"], chinese.first(2).map(&:label)
      assert(chinese.none? { |line| line.text.include?("<") })
      small = langjun.select { |line| line.language == "zkt" }.last
      assert small.text.start_with?("𘬜𘲼 "), "the <small> column keeps its glyphs"
    end

    def test_a_page_without_the_vertical_wrapper_yields_nothing
      assert_empty Nabu::Adapters::KhitanWikisourceParser.new.parse("{{header}}\nno inscription here")
    end
  end
end
