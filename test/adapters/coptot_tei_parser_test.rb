# frozen_string_literal: true

require "test_helper"

# The coptot-tei key reading over the real room answers (test/fixtures/
# coptot/README.md): the room's LXXNU book numbers (B25 = Psalms), OSIS
# keys with inner capitals, and one verse split across both spellings.
class CoptotTeiParserTest < Minitest::Test
  PARSER = Nabu::Adapters::CoptotTeiParser
  TRANSCRIPTS = File.expand_path("../fixtures/coptot/transcripts", __dir__)

  def parse(doc_id) = PARSER.parse(File.read(File.join(TRANSCRIPTS, "#{doc_id}.xml")), label: doc_id)

  def key(label) = PARSER.new("", label: "t").send(:verse_key, label)

  def test_room_book_numbers_read_as_the_lxxnu_old_testament
    result = parse("620006")
    assert_equal %w[ps.1.1 ps.1.2 ps.1.3 ps.1.4 ps.1.5 ps.1.6], result.verses.map(&:urn_tail),
                 "B25 is Psalms in the room's numbering, never the NT parser's 3 John"
    assert_equal "PSA 1.1", result.verses.first.citation
    assert_equal "PSA 1.1", result.verses.first.annotations["tokens"].first["citation_part"]
    assert_equal "sa", result.header.language
  end

  def test_a_verse_split_across_both_spellings_is_one_passage
    verse = parse("610002").verses.find { |v| v.urn_tail == "gen.1.24" }
    refute_nil verse
    assert_equal 2, verse.annotations["parts"], "B01K1V24 part=I + Gen.1.24 part=F"
    assert_equal(1, parse("610002").verses.count { |v| v.key == [1, 1, 24] })
  end

  def test_osis_keys_read_with_their_hub_tokens
    result = parse("633201")
    assert_equal "hos.1.1", result.verses.first.urn_tail
    assert_equal "HOS 1.1", result.verses.first.citation
    assert_equal [50, 1, 1], key("EpJer.1.1"), "inner capitals read"
    assert_equal [33, 2, 3], key("PssSol.2.3")
    assert_equal [21, 1, 1], key("1Macc.1.1")
    assert_equal [25, "incipit"], key("B25incipit")
    assert_equal [101, 1, 1], key("Matt.1.1"), "an NT book by its OSIS name, numbered past the OT"
  end

  def test_unknown_keys_fall_to_the_page
    assert_nil key("B60K1V1"), "no 60th book in LXXNU collection 1"
    assert_nil key("B38KInscriptioV1")
    assert_nil key("Foo.1.1")
  end

  def test_the_header_reads_the_cc_by_sa_statement
    header = parse("633201").header
    assert_equal "https://creativecommons.org/licenses/by-sa/4.0/", header.license_url
    assert_match(/Creative Commons Attribution-ShareAlike 4\.0 International/, header.license_statement)
    assert_match(/Niedersächsische Akademie der Wissenschaften zu Göttingen/, header.copyright)
  end
end
