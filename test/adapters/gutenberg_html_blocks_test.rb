# frozen_string_literal: true

require "test_helper"

# The gutenberg-html block reader, against the real clark-hall fixture
# (byte-verbatim upstream lines): elements are yielded one by one inside
# the region, elements spanning several lines arrive whole, and a region
# that never opens is a parse error.
class GutenbergHtmlBlocksTest < Minitest::Test
  FIXTURE = File.join(Nabu::TestSupport.fixtures("clark-hall"), "31543-h.htm")

  def blocks(from: /name="letter_A"/, to: /\*\*\* END OF THE PROJECT GUTENBERG/)
    Nabu::Adapters::GutenbergHtmlBlocks.new(FIXTURE, from: from, to: to).to_a
  end

  def test_the_region_yields_its_paragraphs_and_headings_in_order
    nodes = blocks
    assert_equal %w[h5 p], nodes.first(2).map(&:name)
    assert_equal "A", nodes.first.text.strip
    assert_equal "h6", nodes.last.name, "the printer's colophon is the last element before END"
    assert_equal 90, nodes.size, "80 entries, 6 sense paragraphs, a note, a heading, a spacer, the colophon"
  end

  def test_a_multi_line_paragraph_arrives_whole_and_nfc
    wyrd = blocks.find { |node| node.at_xpath(".//a[@name='word_wyrd']") }
    assert_match(/\A±wyrd f\. \(m\? n\?\) fate.*weorðan\]\z/m, wyrd.text.gsub(/\s+/, " ").strip)
    assert wyrd.text.unicode_normalized?(:nfc)
  end

  def test_the_closing_pattern_ends_the_region
    nodes = blocks(to: /name="word_aqbaeqdan"/)
    assert_equal "word_aqbacan", nodes.last.at_xpath(".//a")["name"]
  end

  def test_a_region_that_never_opens_is_a_parse_error
    assert_raises(Nabu::ParseError) { blocks(from: /name="letter_Q"/) }
  end

  def test_the_mirror_path_spells_the_collection_layout
    assert_equal "https://gutenberg.pglaf.org/6/1/9/4/61948/61948-h/61948-h.htm",
                 Nabu::Adapters::GutenbergDictionary.mirror_url(61_948)
    assert_equal "https://gutenberg.pglaf.org/0/7/7-h/7-h.htm", Nabu::Adapters::GutenbergDictionary.mirror_url(7)
  end
end
