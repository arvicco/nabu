# frozen_string_literal: true

require "test_helper"

# Nabu::Adapters::MhdbdbTeiParser — the header reader over a real
# fixture header and the per-document citation-scheme choice (::cite), a
# pure function over units whose shapes mirror the census of the full
# corpus (2026-12-13): line numbers restarting per page, per unnumbered
# stanza, and a heading line repeating across unnumbered sections.
class MhdbdbTeiParserTest < Minitest::Test
  Parser = Nabu::Adapters::MhdbdbTeiParser
  FIXTURES = Nabu::TestSupport.fixtures("mhdbdb")

  def test_header_reads_the_restricted_availability
    header = Parser.new.header(File.join(FIXTURES, "tei", "HUB1.tei.xml"))
    assert_equal "HUB1", header.sigle
    assert_equal "restricted", header.status
    assert_equal "no-print", header.display_marker
    assert_equal "CC BY-NC-SA 4.0", header.licence
  end

  def test_header_reads_the_genre_categories_leaf_and_parent_apart
    header = Parser.new.header(File.join(FIXTURES, "tei", "ABG.tei.xml"))
    assert_equal ["Mystik"], header.genres
    assert_equal ["Geistliche Literatur"], header.genre_parents
    assert_equal ["gmh"], header.languages
  end

  def test_numbered_lines_cite_by_their_numbers_alone
    units = [line("1", containers: [["1", 1]]), line("2", containers: [["1", 1]]), line("1", containers: [["2", 2]])]
    refs, scheme, repeats = Parser.cite(units)
    assert_equal %w[1.1 1.2 2.1], refs
    assert_equal ["numbered", 0], [scheme, repeats]
  end

  def test_lines_restarting_per_page_take_the_page
    units = [line("1", page: "1"), line("2", page: "1"), line("1", page: "2")]
    assert_equal [%w[1.1 1.2 2.1], "page", 0], Parser.cite(units)
  end

  def test_unnumbered_stanzas_take_their_ordinal
    units = [line("1", containers: [[nil, 1]]), line("2", containers: [[nil, 1]]), line("1", containers: [[nil, 2]])]
    assert_equal [%w[1.1 1.2 2.1], "ordinal", 0], Parser.cite(units)
  end

  def test_heading_lines_do_not_steer_the_scheme
    units = [line("4", head: true), line("1", containers: [["1", 1]]), line("4", head: true),
             line("1", containers: [["2", 2]])]
    refs, scheme, = Parser.cite(units)
    assert_equal "numbered", scheme
    assert_equal %w[head.4 1.1 head.4 2.1], refs, "the caller disambiguates the repeated heading"
  end

  def test_a_restart_no_element_explains_is_left_as_a_repeat
    units = [line("1"), line("2"), line("1")]
    assert_equal [%w[1 2 1], "numbered", 1], Parser.cite(units)
  end

  private

  def line(number, page: nil, containers: [], head: false)
    Parser::Unit.new(kind: :verse, n: number, head: head, page: page, column: nil, containers: containers,
                     text: "x", tokens: [])
  end
end
