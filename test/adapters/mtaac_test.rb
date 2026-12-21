# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# Nabu::Adapters::Mtaac: the MTAAC gold corpus — Sumerian morphology of
# Ur III texts over the CDLI transliterations, one document per tablet
# (its P-number), one passage per tablet line, gold. Two halves (hand-
# annotated to_dict, ETCSRI-projected external); the to_annotate queue is
# skipped by rule. Fixtures: whole real files, test/fixtures/mtaac/README.md.
class MtaacTest < Minitest::Test
  include AdapterConformance

  FIXTURES = Nabu::TestSupport.fixtures("mtaac")
  LOAN = "urn:nabu:mtaac:P100065"
  ROYAL = "urn:nabu:mtaac:P216736"

  def conformance_adapter = Nabu::Adapters::Mtaac.new

  def conformance_workdir = FIXTURES

  def conformance_expected_source_id = "mtaac"

  def adapter = conformance_adapter

  def document(urn)
    ref = adapter.discover(FIXTURES).find { _1.id == urn } || flunk("no ref #{urn}")
    adapter.parse(ref)
  end

  # -- discovery and the rejected grain ----------------------------------------------------

  def test_discover_yields_both_annotated_halves_by_p_number_and_never_the_queue
    ids = adapter.discover(FIXTURES).map(&:id)
    assert_equal %w[P100065 P100188 P100723 P101791 P102295 P216736 P432299].map { "urn:nabu:mtaac:#{_1}" }, ids
    refute_includes ids, "urn:nabu:mtaac:P456808", "a queued text carries no annotation"
  end

  def test_a_header_only_file_is_skipped_by_rule_never_quarantined
    error = assert_raises(Nabu::DocumentSkipped) { document("urn:nabu:mtaac:P432299") }
    assert_equal "header-only file", error.reason
  end

  def test_the_to_annotate_queue_is_counted_as_skipped_by_rule
    skips = adapter.discovery_skips(FIXTURES)
    assert_equal 1, skips.skipped_by_rule
    assert skips.clean?
    assert_equal ["1 morph/to_annotate files: texts queued for annotation, no annotation"], skips.notes
  end

  def test_a_file_declaring_another_text_is_a_parse_error
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "morph", "to_dict"))
      # P100065's own lines under a header naming another text.
      real = File.read(File.join(FIXTURES, "morph", "to_dict", "P100065.conll"))
      File.write(File.join(dir, "morph", "to_dict", "P100001.conll"), real.sub("P100065", "P100002"))
      ref = adapter.discover(dir).first
      assert_raises(Nabu::ParseError) { adapter.parse(ref) }
    end
  end

  # -- the document ------------------------------------------------------------------------

  def test_one_sumerian_document_per_tablet_and_one_passage_per_line
    doc = document(LOAN)
    assert_equal "sux", doc.language
    assert_equal "P100065", doc.title
    assert_equal 18, doc.passages.size
    assert_equal "#{LOAN}:o.1", doc.passages.first.urn
    assert_equal "1(u) gin₂ ku₃-babbar", doc.passages.first.text
    assert_equal "#{LOAN}:s1.3", doc.passages.last.urn
  end

  def test_tokens_carry_lemma_guide_word_segmentation_and_tag
    token = document(LOAN).passages[1].annotations["tokens"].last
    assert_equal({ "form" => "min-eš₃-ta", "atf" => "min-esz3-ta", "lemma" => "Mineš", "gw" => "1",
                   "segm" => "Minesz[1]-ta", "xpos" => "MN.ABL" }, token)
  end

  def test_a_lemma_takes_the_oracc_spelling_of_the_same_word_and_keeps_its_own
    # epsd2/admin/ur3 P100065 lemmatizes the same "iti" itud[moon].
    month = document(LOAN).passages[1].annotations["tokens"].first
    assert_equal({ "form" => "iti", "atf" => "iti", "lemma" => "itud", "gw" => "month", "segm" => "iti[month]",
                   "xpos" => "N", "lemma_mtaac" => "iti" }, month)
    tukum = document(LOAN).passages.find { _1.urn.end_with?(":o.7") }.annotations["tokens"]
    assert_equal %w[tukum la], tukum.map { _1["lemma"] }, "la 'weigh' is not ePSD2's lal 'hang': left alone"
    assert_equal "ŋuruš", document("urn:nabu:mtaac:P102295").passages.first.annotations["tokens"][1]["lemma"]
  end

  def test_the_tablet_links_to_its_cdli_record
    meta = document(LOAN).metadata
    assert_equal "P100065", meta["cdli_p"]
    assert_equal ["urn:nabu:cdli:p100065"], meta["related"]
    assert_equal "manual", meta["annotation"]
    refute meta.key?("etcsri")
    assert Nabu::Adapters::Mtaac.reference_edges?
  end

  def test_the_etcsri_half_names_its_composite_and_reads_its_own_lemma_convention
    doc = document(ROYAL)
    assert_equal "etcsri-projected", doc.metadata["annotation"]
    assert_equal "Q001444", doc.metadata["etcsri"]
    first = doc.passages.first.annotations["tokens"].first
    assert_equal "da-da", first["lemma"]
    assert_equal "{d}sud₃", doc.passages.find { _1.urn.end_with?(":a.9") }.annotations["tokens"].first["lemma"]
  end

  def test_the_search_form_meets_the_oracc_line_of_the_same_tablet
    # The Oracc edition (epsd2/admin/ur3 P100065, line o 2) reads "iti min-eš₃-ta".
    passage = document(LOAN).passages[1]
    assert_equal Nabu::Normalize.search_form("iti min-eš₃-ta", language: "sux"), passage.text_normalized
  end

  def test_the_manifest_is_open_cc0
    manifest = Nabu::Adapters::Mtaac.manifest
    assert_equal "open", manifest.license_class
    assert_includes manifest.license, "CC0"
    assert_equal "https://github.com/cdli-gh/mtaac_gold_corpus", manifest.upstream_url
  end
end
