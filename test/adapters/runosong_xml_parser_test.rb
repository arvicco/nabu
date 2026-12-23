# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# The runosong item-XML family (SKVR's skvr9A volumes, ERAB's collection
# files), against the SKVR fixture trim; the ERAB shapes (bare lines, page
# markers, unlinked note calls) are pinned in test/adapters/erab_test.rb.
class RunosongXmlParserTest < Minitest::Test
  PARSER = Nabu::Adapters::RunosongXmlParser
  SKVR = Nabu::TestSupport.fixtures("skvr")

  def items(name)
    PARSER.new.each_item(File.join(SKVR, name), label: "skvr").to_a
  end

  def test_items_stream_in_file_order_with_their_attributes
    found = items("sup_skvr_02.xml")
    assert_equal %w[skvr02100010 skvr02100310 skvr02103390], found.map(&:nro)
    assert_equal({ "nro" => "skvr02100010", "p" => "skvr_6285", "y" => "1901", "k" => "skvr_1575" }.keys,
                 found.first.attributes.keys)
    assert_empty found.last.lines, "the cross-reference entry's TEXT is empty"
  end

  def test_meta_fields_are_squeezed_by_element_name
    meta = items("sup_skvr_01_1.xml").first.meta
    assert_equal "I1", meta["OSA"]
    assert_equal "- 15/8 1872.", meta["TMP"]
    assert_equal "Miihkalińe Simana.", nfc(meta["INF"])
  end

  def test_line_numbers_and_note_calls_leave_the_text
    lines = items("sup_skvr_01_1.xml").first.lines
    numbered = lines[3]
    assert_equal ["Jo tulou nüt Pohjom purzi,", "260"], [nfc(numbered.text), numbered.number]
    noted = lines[10]
    assert_equal "Nebä mestazi merehi,†", noted.text
    assert_equal ["#1† merehgi."], noted.notes
    assert_equal %w[prose editorial], lines.last(2).map(&:kind)
  end

  def test_inline_markup_keeps_its_text
    lines = items("sup_skvr_01_1.xml").first.lines
    assert_includes lines.map { |l| nfc(l.text) }, "Tahi tagloa vahäizen.", "SUP i stays in the word"
    assert_includes lines.map { |l| nfc(l.text) }, "Ülittsi meren üheksän,", "KA ts stays in the word"
  end

  def test_the_rejected_rendering_parses_too_with_inline_numbers
    line = items("skvr_14.xml").first.lines.find { |l| l.text.include?("Öksy") }
    assert_equal "5 Öksy suuree soisee korpee.", line.text
    assert_nil line.number
  end

  # The parser hands upstream bytes through (decomposed letters stay
  # decomposed); the adapters normalize at their boundary.
  def nfc(text) = text.unicode_normalize(:nfc)

  def test_broken_xml_is_a_parse_error
    Dir.mktmpdir do |dir|
      path = File.join(dir, "bad.xml")
      File.write(path, %(<R><ITEM nro="a"><TEXT><V>x</TEXT></ITEM></R>))
      assert_raises(Nabu::ParseError) { PARSER.new.each_item(path, label: "t").to_a }
    end
  end
end
