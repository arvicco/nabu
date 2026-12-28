# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# BOMM adapter tests: the lemmatised Montferrand consular accounts against
# the trimmed real repository tree in test/fixtures/bomm (two registers of
# the eight; the rejected grains pinned beside them).
class BommTest < Minitest::Test
  include AdapterConformance

  FIXTURES = Nabu::TestSupport.fixtures("bomm")

  def conformance_adapter = Nabu::Adapters::Bomm.new
  def conformance_workdir = FIXTURES
  def conformance_expected_source_id = "bomm"

  def adapter = Nabu::Adapters::Bomm.new
  def refs = adapter.discover(FIXTURES).to_a
  def document(urn) = adapter.parse(refs.find { |ref| ref.id == urn })

  def test_manifest_quotes_the_readme_licence
    manifest = Nabu::Adapters::Bomm.manifest
    assert_equal "bomm", manifest.id
    assert_equal "attribution", manifest.license_class
    assert_match(/Medieval texts are free of known copyright restrictions/, manifest.license)
    assert_match(/CC BY-SA 4\.0/, manifest.license)
    assert_equal "bomm-tei", manifest.parser_family
  end

  def test_one_document_per_register_in_file_order
    assert_equal %w[urn:nabu:bomm:cc155 urn:nabu:bomm:cc160], refs.map(&:id)
    assert_equal(%w[CC155 CC160], refs.map { |ref| ref.metadata["register"] })
  end

  def test_an_unfetched_workdir_yields_nothing
    Dir.mktmpdir { |dir| assert_empty adapter.discover(dir).to_a }
  end

  def test_the_rejected_grains_are_skipped_by_rule
    skips = adapter.discovery_skips(FIXTURES)
    assert_equal 2, skips.skipped_by_rule
    assert_equal 0, skips.unrecognized
    assert(skips.notes.any? { |note| note.start_with?("xml/Montferrand.xml: skipped by rule") })
    assert(skips.notes.any? { |note| note.start_with?("xml/Flamenca.xml: skipped by rule") })
  end

  def test_passages_are_the_editions_entries_with_their_words
    doc = document("urn:nabu:bomm:cc155")
    assert_equal 9, doc.size
    first = doc.first
    assert_equal "urn:nabu:bomm:cc155:CC1.1", first.urn
    assert_equal "pro", first.language
    assert first.text.start_with?("Remenbransa sia que li cosols foront meis noel al meis de feureir")
    refute_match(/février|n\. st\./, first.text, "the editor's normalized date is not text")
    assert_equal "entry", first.annotations["kind"]
    assert_equal ["février 1274 n st."], first.annotations["dates"]
  end

  def test_every_word_carries_its_dom_lemma
    tokens = document("urn:nabu:bomm:cc155").first.annotations["tokens"]
    assert_equal({ "form" => "Remenbransa", "lemma" => "remembransa" }, tokens[0])
    assert_equal({ "form" => "sia", "lemma" => "ęser", "gloss_ref" => "gloss_e39_3" }, tokens[1])
    assert_equal "que2", tokens[2]["lemma"], "DOM homograph numbers stay in the stored token"
  end

  def test_a_struck_passage_stays_between_brackets_and_gaps_are_marked
    doc = document("urn:nabu:bomm:cc155")
    assert_includes doc.find { |p| p.urn.end_with?(":CC1.9") }.text, "P. Bonome ⟦bozom⟧. lo jorn"
    assert_includes document("urn:nabu:bomm:cc160").find { |p| p.urn.end_with?(":CC6.11") }.text, "Item […] que"
  end

  def test_an_occitan_heading_is_a_passage_with_the_elision_closed
    heading = document("urn:nabu:bomm:cc160").find { |p| p.urn.end_with?(":h1") }
    assert_equal "Lo fait d'Erbers", heading.text
    assert_equal "heading", heading.annotations["kind"]
  end

  def test_register_metadata_carries_date_and_place
    doc = document("urn:nabu:bomm:cc155")
    assert_equal "Montferrand", doc.metadata["place"]
    assert_equal 1274, doc.metadata["date"]["not_before"]
    assert_equal "artifact", doc.metadata["date"]["class"]
    assert_equal "Montferrand, accounts of the consuls — register CC 155 (1274)", doc.title
  end

  def test_the_lemma_index_strips_the_homograph_number_and_skips_numerals
    spec = Nabu::LemmaKeys.spec_for("bomm")
    assert_equal ["que"], Nabu::LemmaKeys.lemmas({ "form" => "que", "lemma" => "que2" }, spec)
    assert_empty Nabu::LemmaKeys.lemmas({ "form" => "XII", "lemma" => "@num@" }, spec)
  end
end
