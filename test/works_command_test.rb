# frozen_string_literal: true

require "test_helper"

# The work registry on the command surfaces (Store::WorkRegistry): the
# `nabu show` work line, `search --by-work`'s folded hits, and its refusal
# of the lanes it does not group. The rows are real catalogue rows
# (2026-12-13): the Iliad in Perseus' Greek and English and the CLLG
# Thesaurus edition.
class WorksCommandTest < Minitest::Test
  include StoreTestDB

  PERSEUS = "urn:cts:greekLit:tlg0012.tlg001.perseus-grc2"
  ENGLISH = "urn:cts:greekLit:tlg0012.tlg001.perseus-eng4"
  CLLG = "urn:cts:greekLit:tlg0012.tlg001.cllg-grc1"

  def setup
    @catalog = store_test_db
    @sources = {}
    {
      PERSEUS => ["perseus-greek", "grc", "Iliad", "μῆνιν ἄειδε θεὰ Πηληϊάδεω Ἀχιλῆος"],
      ENGLISH => ["perseus-greek", "eng", "Iliad", "Sing, O goddess, the anger [ mênis] of Achilles son of Peleus,"],
      CLLG => ["cllg-freed", "grc", "Ilias", "Μῆνιν ἄειδε θεὰ Πηληϊάδεω Ἀχιλῆος"]
    }.each { |urn, (slug, language, title, line)| seed(slug, urn, language, title, line) }
    Nabu::Store::WorkRegistry.rebuild!(catalog: @catalog,
                                       declared: Nabu::Store::WorkRegistry::Declared.new(holders: []))
  end

  def seed(slug, urn, language, title, line)
    source = @sources[slug] ||= Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: "TestAdapter",
                                                           license_class: "open")
    doc = Nabu::Store::Document.create(source_id: source.id, urn: urn, title: title, language: language,
                                       content_sha256: "x", revision: 1)
    @catalog[:passages].insert(document_id: doc.id, urn: "#{urn}:1.1", sequence: 0, language: language,
                               text: line, text_normalized: line, content_sha_raw: "x", revision: 1,
                               withdrawn: false, annotations_json: "{}")
  end

  def render(method, *args, **kwargs)
    out, = capture_io { Nabu::CLI.new.send(method, *args, **kwargs) }
    out
  end

  def test_show_names_the_work_and_its_other_holdings
    result = Nabu::Query::Show.new(catalog: @catalog).run("#{PERSEUS}:1.1")
    out = render(:print_work_footer, @catalog, result)

    assert_match(/^  work: Iliad \(cts:tlg0012\.tlg001\) — this document: edition; 2 other holdings$/, out)
    assert_match(/^    #{Regexp.escape(CLLG)} \[grc\] cllg-freed, edition$/, out)
    assert_match(/^    #{Regexp.escape(ENGLISH)} \[eng\] perseus-greek, translation$/, out)
  end

  def test_show_is_silent_for_a_document_in_no_work
    seed("perseus-greek", "urn:cts:greekLit:tlg0012.tlg002.perseus-grc2", "grc", "Odyssey", "ἄνδρα μοι ἔννεπε")
    result = Nabu::Query::Show.new(catalog: @catalog).run("urn:cts:greekLit:tlg0012.tlg002.perseus-grc2")

    assert_equal "", render(:print_work_footer, @catalog, result)
  end

  def test_by_work_folds_the_other_holdings_under_the_first_hit
    hits = [PERSEUS, CLLG].map do |urn|
      Nabu::Query::Search::Result.new(urn: "#{urn}:1.1", language: "grc", text: "", snippet: "μῆνιν ἄειδε",
                                      document_title: nil, license_class: "open")
    end
    groups = Nabu::Query::PassageCopies.new(catalog: @catalog).group(hits)
    out = render(:print_search_results, groups.map(&:hit), groups: groups)

    assert_match(/^#{Regexp.escape(PERSEUS)}:1\.1 \[grc\]$/, out)
    refute_match(/^#{Regexp.escape(CLLG)}:1\.1 \[grc\]$/, out)
    assert_match(/^  = Iliad 1\.1 — also 1: #{Regexp.escape(CLLG)}:1\.1$/, out)
    assert_match(/^note: --by-work: one hit per passage held \(1 more hit folded under them\)$/, out)
  end

  def parallel_hit(urn, score)
    Nabu::Query::Parallels::Hit.new(urn: urn, language: "grc", document_title: nil, license_class: "open",
                                    score: score, shared_gram_count: 9, loci: 1, evidence: ["μηνιν αειδε θεα"])
  end

  # `parallels`: the anchor's copies on one "also held in" line, a hit's
  # copies under it, the hit composed before the anchor marked and first.
  def test_parallels_print_the_copies_on_one_line_and_mark_the_earlier_text
    result = Nabu::Query::Parallels::Result.new(anchor_urn: "#{PERSEUS}:1.1", anchor_title: "Iliad", gram_count: 3,
                                                hits: [], lemma_echoes: [])
    source = Nabu::Query::Works::Group.new(hit: parallel_hit("urn:d:older:1", 0.2), key: nil, title: nil,
                                           citation: nil, others: [parallel_hit("urn:d:older-copy:1", 0.2)])
    later = Nabu::Query::Works::Group.new(hit: parallel_hit("urn:d:later:1", 0.4), key: nil, title: nil,
                                          citation: nil, others: [])
    folded = Nabu::Query::PassageCopies::FoldedParallels.new(
      anchor_copies: [parallel_hit("#{CLLG}:1.1", 0.5)], groups: [source, later], lemma_echoes: [],
      earlier: ["urn:d:older:1"]
    )
    out = render(:print_parallels, result, urn: "#{PERSEUS}:1.1", long: false, folded: folded, limit: 15)

    assert_match(/^  also held in 1: #{Regexp.escape(CLLG)}:1\.1$/, out)
    assert_match(/^urn:d:older:1 \[grc\]  score 0\.20 · 9 grams · composed earlier$/, out)
    assert_match(/^    = also 1: urn:d:older-copy:1$/, out)
    assert_match(/^urn:d:later:1 \[grc\]  score 0\.40 · 9 grams$/, out)
    assert_operator out.index("urn:d:older:1"), :<, out.index("urn:d:later:1")
    assert_match(/^2 parallels from 3 grams/, out)
    assert_match(/^note: copies of one passage .* texts composed before the anchor .* come first$/, out)
  end

  def test_search_names_the_rule_when_it_moved_the_head_of_the_page
    hits = [CLLG].map do |urn|
      Nabu::Query::Search::Result.new(urn: "#{urn}:1.1", language: "grc", text: "", snippet: "μῆνιν ἄειδε",
                                      document_title: nil, license_class: "open")
    end
    out = render(:print_search_results, hits, precedence: true)

    assert_match(/^note: the earliest-composed text holding these words as one phrase leads/, out)
    refute_match(/earliest-composed/, render(:print_search_results, hits))
  end

  def test_by_work_refuses_the_lanes_it_does_not_group
    _out, err, status = run_cli(%w[search μῆνιν --by-work --fuzzy])
    assert_equal 1, status
    assert_match(/--by-work groups plain text search hits — it does not compose with --fuzzy/, err)

    _out, err, = run_cli(%w[search --by-work])
    assert_match(/does not compose with an empty query/, err)
  end

  def run_cli(argv)
    status = nil
    out, err = capture_io do
      Nabu::CLI.start(argv)
    rescue SystemExit => e
      status = e.status
    end
    [out, err, status]
  end
end
