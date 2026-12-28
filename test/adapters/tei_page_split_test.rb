# frozen_string_literal: true

require "test_helper"

# TeiPageSplit: a citation unit that runs over a whole printed volume is
# cited page by page, at the edition's own page breaks — in the epidoc
# family (First1K: the pb with no @ed) and the cllg-tei family (the pb its
# header's page tree declares). Off the two real page-split samples:
# the Chronicon Paschale (First1K, chapter 2 kept over Dindorf's pages
# 32-35) and the De virtutibus et vitiis (CLLG, section 14 kept over
# Büttner-Wobst's pages 3-7). A small limit, with no length gate, stands
# in for the real rule; the samples are short, so the real rule's length
# gate keeps them whole.
class TeiPageSplitTest < Minitest::Test
  FIRST1K = File.join(Nabu::TestSupport.fixtures("first1k"), "pages", "tlg2371.tlg001.1st1K-grc1.xml")
  FIRST1K_URN = "urn:cts:greekLit:tlg2371.tlg001.1st1K-grc1"
  CLLG = File.join(Nabu::TestSupport.fixtures("cllg-freed"), "pages", "tlg3023.tlg002.cllg-grc1.xml")
  CLLG_URN = "urn:cts:greekLit:tlg3023.tlg002.cllg-grc1"

  # A page limit with no length gate (nil: never split).
  def rule(pages) = pages && Nabu::Adapters::TeiPageSplit::Rule.new(pages: pages, length: 0)

  def epidoc(page_split)
    Nabu::Adapters::EpidocParser.new.parse(FIRST1K, urn: FIRST1K_URN, language: "grc", page_split: rule(page_split))
  end

  def cllg(page_split)
    Nabu::Adapters::CllgTeiParser.new.parse(CLLG, urn: CLLG_URN, language: "grc", page_split: rule(page_split))
  end

  def citations(document) = document.map { |passage| passage.urn.delete_prefix("#{document.urn}:") }

  def test_an_epidoc_leaf_over_the_limit_is_cited_page_by_page
    whole = epidoc(nil)
    split = epidoc(3)

    assert_equal %w[1 2], citations(whole)
    assert_equal %w[1 2.p32 2.p33 2.p34 2.p35], citations(split)
    assert_equal whole.to_a.first, split.to_a.first, "chapter 1, on one page, keeps its citation and text"
    chapter = whole.to_a.last
    pages = split.to_a.drop(1)
    assert_equal chapter.text, pages.map(&:text).join(" "), "the pages hold the chapter's text, in order"
    assert pages.first.text.start_with?("ΕΠΙΤΟΜΗ"), pages.first.text[0, 40]
    assert_includes pages[1].text, "Εἰς τὸν Ἀδάμ."
    assert_equal (0...split.size).to_a, split.map(&:sequence)
  end

  def test_an_epidoc_leafs_notes_ride_the_page_they_are_met_on
    chapter = epidoc(nil).to_a.last
    pages = epidoc(3).to_a.drop(1)

    assert_equal(chapter.annotations["notes"], pages.flat_map { |page| page.annotations.fetch("notes", []) })
    assert_equal([3, 4, 6, 4], pages.map { |page| page.annotations["notes"].size })
    assert_equal "P 19 R 40 V 17", pages.first.annotations["notes"].first["text"]
  end

  def test_an_epidoc_leaf_within_the_limit_reads_exactly_as_before
    assert_equal epidoc(nil).to_a, epidoc(4).to_a
  end

  def test_a_cllg_unit_over_the_limit_is_cited_page_by_page_of_the_header_page_tree
    whole = cllg(nil)
    split = cllg(4)
    section = whole.to_a.last

    assert_equal "#{CLLG_URN}:14", section.urn
    assert_equal citations(whole)[0..-2], citations(split)[0..13], "sections within the limit keep their citation"
    assert_equal %w[14.p3 14.p4 14.p5 14.p6 14.p7], citations(split).last(5)
    assert_equal section.text, split.to_a.last(5).map(&:text).join(" ")
    assert split.to_a[-5].text.start_with?("Δίωνος Κοκκιανοῦ"), split.to_a[-5].text[0, 40]
    assert_equal whole.to_a, cllg(5).to_a, "five pages is within a limit of five"
  end

  def test_the_cllg_page_tree_is_the_one_level_pb_tree_beside_the_citing_one
    header = Nabu::Adapters::CllgTeiParser.header(CLLG)

    assert_equal "/TEI/text/body/div[@type='section']", header.tree.first.xpath.source
    assert_equal "/TEI/text/body//pb[@ed='BüttnerWobst']", header.pages.xpath.source
  end

  def test_the_first1k_adapter_splits_at_the_shared_limit
    assert_equal 40, Nabu::Adapters::TeiPageSplit::SPLIT_PAGES
    assert_equal Nabu::Adapters::TeiPageSplit::SPLIT_PAGES, Nabu::Adapters::First1kGreek.new.page_split
    assert_nil Nabu::Adapters::Perseus.new.page_split, "the Perseus trees cite every leaf whole"
    assert_equal 12, Nabu::Adapters::TcpXmlParser::SPLIT_PAGES
    assert_equal 60, Nabu::Adapters::BfmTeiParser::SPLIT_PAGES
    assert_equal 100, Nabu::Adapters::CorpusCorporumTeiParser::SPLIT_COLUMNS
  end

  EEBO = File.join(Nabu::TestSupport.fixtures("eebo-tcp"), "pages", "A03618.P4.xml")
  EEBO_NUMBERED = File.join(Nabu::TestSupport.fixtures("eebo-tcp"), "texts", "phase1", "A5", "A57617.P4.xml")
  BFM = File.join(Nabu::TestSupport.fixtures("bfm"), "pages", "escoufle.xml")
  CORPORUM = File.join(Nabu::TestSupport.fixtures("corpus-corporum"), "pages", "6931.xml")

  def tcp(path, page_split)
    Nabu::Adapters::TcpXmlParser.new.parse(path, urn: "urn:nabu:eebo-tcp:#{File.basename(path, '.P4.xml')}",
                                                 language: "eng", notes: true, page_split: rule(page_split))
  end

  def test_a_tcp_unit_over_the_limit_is_cited_by_its_page_images_when_no_page_is_numbered
    whole = tcp(EEBO, nil)
    split = tcp(EEBO, 4)
    paragraph = whole.to_a.last

    assert_equal "urn:nabu:eebo-tcp:A03618:d3.p1", paragraph.urn
    assert_equal %w[d3.p1.im5 d3.p1.im6 d3.p1.im6:b2 d3.p1.im7 d3.p1.im7:b2], citations(split).last(5),
                 "two printed pages to a page image: the second takes the belt"
    assert_equal paragraph.text, split.to_a.last(5).map(&:text).join(" ")
    assert split.to_a[-5].text.start_with?("IT IS DAYLY PRAYDE"), split.to_a[-5].text[0, 40]
    within = tcp(EEBO, 5).to_a.last
    assert_equal [paragraph.urn, paragraph.text, paragraph.annotations], [within.urn, within.text, within.annotations],
                 "five pages is within a limit of five"
  end

  def test_a_tcp_unit_is_cited_by_its_printed_page_number_and_keeps_the_page_in_force
    whole = tcp(EEBO_NUMBERED, nil)
    split = tcp(EEBO_NUMBERED, 1)
    paragraph = whole.to_a.find { |passage| passage.urn.end_with?(":d2.p6") }
    pages = split.to_a.select { |passage| passage.urn.include?(":d2.p6.") }

    assert_equal(%w[d2.p6.pg2 d2.p6.pg3], pages.map { |passage| passage.urn.split(":").last })
    assert_equal(%w[2 3], pages.map { |passage| passage.annotations["page"] })
    assert_equal paragraph.text, pages.map(&:text).join(" ")
    assert_equal paragraph.annotations.except("page"), pages.first.annotations.except("page")
  end

  def test_a_bfm_prose_block_over_the_limit_is_cited_page_by_page
    whole = Nabu::Adapters::BfmTeiParser.new.parse(BFM, urn: "urn:nabu:bfm:escoufle", language: "fro")
    split = Nabu::Adapters::BfmTeiParser.new.parse(BFM, urn: "urn:nabu:bfm:escoufle", language: "fro",
                                                        page_split: rule(2))

    assert_equal %w[d1.p1], citations(whole)
    assert_equal %w[d1.p1.pg1 d1.p1.pg2 d1.p1.pg3], citations(split), "the body opens on page 1, marked before <body>"
    assert_equal(%w[1 2 3], split.map { |passage| passage.annotations["page"] })
    assert_equal whole.to_a.first.text, split.map(&:text).join(" ")
    assert split.to_a.first.text.start_with?("Que sages"), split.to_a.first.text[0, 30]
  end

  def test_a_corpus_corporum_unit_over_the_limit_is_cited_column_by_column
    parse = lambda do |limit|
      Nabu::Adapters::CorpusCorporumTeiParser.new.parse(CORPORUM, urn: "urn:nabu:corpus-corporum:6931",
                                                                  language: "lat", page_split: rule(limit))
    end
    whole = parse.call(nil)
    split = parse.call(3)

    assert_equal %w[d1.p1], citations(whole)
    assert_equal %w[d1.p1.c0935C d1.p1.c0936C d1.p1.c0937A d1.p1.c0937B], citations(split)
    assert_equal(%w[0935C 0936C 0937A 0937B], split.map { |passage| passage.annotations["column"] })
    assert_equal whole.to_a.first.text, split.map(&:text).join(" ")
    assert_equal whole.to_a, parse.call(4).to_a
  end

  def test_a_unit_shorter_than_the_length_gate_keeps_its_citation_however_many_pages
    gated = Nabu::Adapters::EpidocParser.new.parse(FIRST1K, urn: FIRST1K_URN, language: "grc", page_split: 3)
    rule = Nabu::Adapters::TeiPageSplit::Rule.new(pages: 3)

    assert_equal %w[1 2], citations(gated), "6,489 characters over four pages: the gate holds"
    assert_equal 100_000, rule.length
    refute rule.split?(4, "x" * 99_999)
    assert rule.split?(4, "x" * 100_000)
    refute rule.split?(3, "x" * 100_000)
    assert_equal 12, Nabu::Adapters::TeiPageSplit.rule(12).pages
    assert_nil Nabu::Adapters::TeiPageSplit.rule(nil)
  end

  def test_a_page_label_and_its_belt
    assert_equal "p0", Nabu::Adapters::TeiPageSplit.label(nil)
    assert_equal "p12_bis", Nabu::Adapters::TeiPageSplit.label(" 12 bis ")
    assert_equal "c637A", Nabu::Adapters::TeiPageSplit.label("637A", mark: "c")
    assert_equal %w[2.p5 2.p6 2.p5:b2], Nabu::Adapters::TeiPageSplit.citations("2", %w[5 6 5])
  end
end
