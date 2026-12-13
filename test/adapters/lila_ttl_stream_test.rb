# frozen_string_literal: true

require "test_helper"

# LilaTtlStream: the lila-ttl Turtle subset read one paragraph at a time
# (the Latin WordNet revision's lwn31.ttl is 47.8 MB — too big for the
# whole-text scan). The contract is equality with the whole-text parser on
# the same bytes, so the family's grammar is never forked. Fixture: the
# trimmed real lwn31.ttl of the latin-wordnet-circse source.
class LilaTtlStreamTest < Minitest::Test
  FIXTURE = File.join(Nabu::TestSupport.fixtures("latin-wordnet-circse"), "lwn31.ttl")

  def lines
    File.readlines(FIXTURE, encoding: "UTF-8")
  end

  def stream(input = lines)
    Nabu::Adapters::LilaTtlStream.new.each_statement(input).to_a
  end

  def test_the_stream_yields_exactly_what_the_whole_text_parser_reads
    whole = Nabu::Adapters::LilaTtlParser.new.statements(File.read(FIXTURE, encoding: "UTF-8"))
    assert_equal whole, stream
    assert_operator whole.size, :>, 100
  end

  def test_prefixes_persist_across_paragraphs
    babylon = stream.select { |s| s.subject.end_with?("LexicalEntry/l_391") }
    assert_includes babylon.map(&:object), "http://lila-erc.eu/data/id/lemma/391",
                    "lilaLemma: declared in the first paragraph expands in a later one"
  end

  def test_a_blank_line_inside_an_unfinished_statement_does_not_cut_it
    input = lines
    at = input.index { |line| line.start_with?("wordnetLexicalEntry:l_391 a ontolex:LexicalEntry;") }
    input.insert(at + 1, "\n")
    assert_equal stream, stream(input)
  end

  def test_a_parse_failure_names_the_line_in_the_whole_file
    input = lines
    at = input.index { |line| line.include?('rdfs:label "urbs"') }
    input[at] = input[at].sub('"urbs"', "urbs?")
    error = assert_raises(Nabu::ParseError) { stream(input) }
    assert_match(/at line #{at + 1}\z/, error.message)
  end

  def test_without_a_block_it_is_an_enumerator
    assert_kind_of Enumerator, Nabu::Adapters::LilaTtlStream.new.each_statement(lines)
  end
end
