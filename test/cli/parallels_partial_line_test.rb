# frozen_string_literal: true

require "test_helper"

# `nabu parallels` ends an answer the bounded engine cut short
# (Query::ParallelsBounded) with one line saying what it compared, names
# under a hit its document's other matching passages ("also:", capped with
# the count) and marks a text of the passage's own date.
class ParallelsPartialLineCliTest < Minitest::Test
  include StoreTestDB

  COVERAGE = Nabu::Query::ParallelsBounds::Coverage.new(runs_total: 640, runs_compared: 160, runs_stopped: :cap,
                                                        ranked: true, lemmas_total: 0, lemmas_compared: 0,
                                                        lemmas_stopped: nil)

  def setup
    @catalog = store_test_db
    @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
  end

  def teardown
    @fulltext.disconnect
  end

  def hit(urn)
    Nabu::Query::Parallels::Hit.new(urn: urn, language: "grc", document_title: "Luke", license_class: "open",
                                    score: 0.03, shared_gram_count: 3, loci: 6, evidence: ["αμην λεγω υμιν οτι"])
  end

  def printed(result, folded)
    copies = Nabu::Query::PassageCopies.new(catalog: @catalog, fulltext: @fulltext)
    out, = capture_io do
      Nabu::CLI.new.send(:print_parallels, result, urn: "urn:a:1", long: false, folded: folded, limit: 15,
                                                   copies: copies)
    end
    out
  end

  def result(hits: [], also: {})
    Nabu::Query::ParallelsBounds::Result.new(anchor_urn: "urn:a:1", anchor_title: "A", gram_count: 640,
                                             hits: hits, lemma_echoes: [], coverage: COVERAGE, also: also)
  end

  def folded(groups: [], contemporaries: [])
    Nabu::Query::PassageCopies::FoldedParallels.new(anchor_copies: [], groups: groups, lemma_echoes: [],
                                                    earlier: [], contemporaries: contemporaries)
  end

  def test_a_partial_parallels_answer_says_what_it_compared
    assert_includes printed(result, folded), "note: partial — compared the 160 rarest of 640 four-word runs\n"
  end

  def test_a_hit_names_its_documents_other_matching_passages_capped_with_the_count
    luke = "urn:nabu:sblgnt:luke:18.29"
    loci = (1..5).map do |i|
      Nabu::Query::ParallelsBounds::Locus.new(urn: "urn:nabu:sblgnt:luke:22.3#{i}", runs: 6 - i,
                                              words: "κρινοντεσ τασ δωδεκα φυλασ", score: 0.1 - (i * 0.01))
    end
    group = Nabu::Query::Works::Group.new(hit: hit(luke), key: nil, title: nil, citation: nil, others: [])
    out = printed(result(hits: [hit(luke)], also: { luke => loci }), folded(groups: [group], contemporaries: [luke]))

    assert_includes out, "#{luke} [grc]  score 0.03 · 3 grams · 6 loci · same date\n"
    assert_includes out, "  also: urn:nabu:sblgnt:luke:22.31 (5 runs: κρινοντεσ τασ δωδεκα φυλασ), " \
                         "urn:nabu:sblgnt:luke:22.32 (4 runs: κρινοντεσ τασ δωδεκα φυλασ), " \
                         "urn:nabu:sblgnt:luke:22.33 (3 runs: κρινοντεσ τασ δωδεκα φυλασ) … and 2 more (--long)\n"
  end

  # A text of the passage's own date admitted from below the page's cut
  # (Query::ParallelsContemporaries) brings the rule's line.
  def test_an_admitted_contemporary_brings_the_rule
    luke = "urn:nabu:sblgnt:luke:18.29"
    group = Nabu::Query::Works::Group.new(hit: hit(luke), key: nil, title: nil, citation: nil, others: [])
    admitted = result(hits: [hit(luke)]).with(admitted: [luke])

    assert_includes printed(admitted, folded(groups: [group], contemporaries: [luke])),
                    "note: #{Nabu::Query::ParallelsContemporaries::NOTE}\n"
    refute_includes printed(result(hits: [hit(luke)]), folded(groups: [group], contemporaries: [luke])),
                    Nabu::Query::ParallelsContemporaries::NOTE
  end
end
