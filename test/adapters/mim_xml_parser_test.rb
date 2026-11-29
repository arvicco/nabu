# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# The mim-xml family reader, against the real Saga Corpus fixtures
# (test/fixtures/saga-corpus/README.md): the streamed header, the
# sentence walk with its citation parts, and the surface join.
class MimXmlParserTest < Minitest::Test
  DIR = File.join(Nabu::TestSupport.fixtures("saga-corpus"), "release")

  def test_the_header_is_read_without_walking_the_text
    header = Nabu::Adapters::MimXmlParser.header(File.join(DIR, "F1E.xml"))
    assert_equal "F1E", header.id
    assert_equal "Snorri Sturluson", header.fields["author"]
    assert_equal "1991", header.fields["edition_year"]
    assert_equal "231502", header.fields["declared_words"]
    assert_equal "2018-02-28", header.fields["processed"]
  end

  def test_sentences_carry_the_part_ordinal_and_name_and_the_div_numbers
    sentences = []
    Nabu::Adapters::MimXmlParser.new(File.join(DIR, "F1E.xml")).each_sentence { |s| sentences << s }
    assert_equal([[1, "Prologus (Jöfraskinna)", "1", "1", "1"], [2, "Prologus (Frísbók)", "1", "1", "1"]],
                 sentences.map { |s| [s.part, s.part_name, s.chapter, s.paragraph, s.number] })
  end

  def test_the_join_hugs_closing_and_opening_punctuation
    sentences = []
    Nabu::Adapters::MimXmlParser.new(File.join(DIR, "F0T.xml")).each_sentence { |s| sentences << s }
    assert_equal "«Nei,» segir Úlfur, «það dugir ekki.", sentences.last.text
  end

  def test_malformed_xml_and_unexpected_children_raise
    Dir.mktmpdir do |dir|
      broken = File.join(dir, "F00.xml")
      File.write(broken, "<mimDoc><teiHeader>")
      assert_raises(Nabu::Adapters::MimXmlParser::Error) { Nabu::Adapters::MimXmlParser.new(broken).each_sentence { nil } }
      odd = File.join(dir, "F01.xml")
      File.write(odd, File.read(File.join(DIR, "F0K.xml")).sub('<c type="punctuation">.</c>', "<x/>"))
      assert_raises(Nabu::Adapters::MimXmlParser::Error) { Nabu::Adapters::MimXmlParser.new(odd).each_sentence { nil } }
    end
  end
end
