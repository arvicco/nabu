# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# Nabu::Adapters::CagTei: the Commentaria in Aristotelem Graeca in TEI
# (CAG-TEI v1.3.0), one document per commentary, one passage per printed
# line cited by CAG page and line. Fixture: three upstream files — the
# Rhetoric paraphrase fragment whole (CAG XXI.2, pp. 330–334), Themistius'
# Metaphysics Λ in Latin trimmed to its first section (CAG V.5, pp. 1–4),
# Michael on De incessu trimmed to lemmata 0–5 (CAG XXII.2, pp. 135–146) —
# with their works.tsv rows and one provenance list (a rejected grain).
class CagTeiTest < Minitest::Test
  include AdapterConformance

  FIXTURES = Nabu::TestSupport.fixtures("cag-tei")
  RHET = "urn:cts:greekLit:tlg4026.tlg003.humanitext-grc1"
  LATIN = "urn:cts:greekLit:tlg2001.tlg044.humanitext-lat1"
  MICHAEL = "urn:cts:greekLit:tlg4034.tlg005.humanitext-grc1"

  def adapter = Nabu::Adapters::CagTei.new
  def conformance_adapter = adapter
  def conformance_workdir = FIXTURES
  def conformance_expected_source_id = "cag-tei"

  def parsed(urn)
    @parsed ||= {}
    @parsed[urn] ||= adapter.parse(adapter.discover(FIXTURES).find { |ref| ref.id == urn })
  end

  def passage(urn, key)
    parsed(urn).find { |p| p.urn == "#{urn}:#{key}" } or flunk "no passage #{urn}:#{key}"
  end

  def test_manifest_quotes_the_licence
    manifest = adapter.manifest
    assert_equal "attribution", manifest.license_class
    assert_match(/is in the public domain/, manifest.license)
    assert_match(/Creative Commons Attribution 4\.0 International License \(CC BY 4\.0\)/, manifest.license)
    assert_equal "cag-tei", manifest.parser_family
  end

  def test_discover_yields_each_commentary_by_its_own_cts_urn
    refs = adapter.discover(FIXTURES).to_a
    assert_equal [LATIN, RHET, MICHAEL], refs.map(&:id)
    assert_equal "XXII.2", refs.last.metadata["cag_volume"]
  end

  def test_a_passage_is_a_printed_line_cited_by_page_and_line
    line = passage(RHET, "330.2")
    assert_equal "18. Ἐρώτα δὲ αὐτὸν τετραχῶς· τοσοῦτοι γάρ εἰσι τῶν ἐρωτήσεων", line.text
    assert_equal "grc", line.language
    assert_equal [{ "n" => "2", "text" => "ἐρώτα Séguier s: ἐρωτᾶι P" }], line.annotations["apparatus"]
  end

  def test_an_uncounted_line_takes_a_letter_after_the_counted_line_before_it
    head = passage(RHET, "330.0a")
    assert_equal "FRAGMENTVM PARAPHRASIS IN ARISTOTELIS RHETORICA", head.text
    assert head.annotations["head"]
    assert_equal "lat", head.language, "a Latin title in a Greek file is Latin"
    assert_equal "Versio Finzii", passage(LATIN, "1.3a").text
  end

  def test_an_apparatus_entry_citing_two_lines_stays_with_its_printed_reference
    entries = passage(RHET, "331.12").annotations["apparatus"]
    assert_equal(%w[12 12-13], entries.map { |entry| entry["n"] })
    assert entries.last["text"].start_with?("τὴν ἐ| finis versus |")
  end

  def test_bekker_and_older_edition_references_ride_their_lines
    inline = passage(RHET, "330.7")
    assert_equal ["1419a1"], inline.annotations["bekker"], "the Rhetoric's bracketed Bekker mark"
    assert_equal [{ "ed" => "Spengel 1867", "unit" => "line", "n" => "15" }],
                 passage(RHET, "330.13").annotations["older_editions"]
    lemma = passage(MICHAEL, "137.9")
    assert_equal ["704b12"], lemma.annotations["bekker"], "the lemma's Bekker reference lands on its first line"
    assert lemma.annotations["lemma"]
    assert_equal "1.1", lemma.annotations["ref"]
    refute passage(MICHAEL, "137.8").annotations.key?("bekker"), "never on the line before the division"
  end

  def test_a_misprint_keeps_the_printed_form_with_the_correction_beside
    line = passage(MICHAEL, "145.6")
    assert_includes line.text, "συνεχίζονταί"
    refute_includes line.text, "συνεχίζονται τὰ"
    assert_equal [{ "sic" => "συνεχίζονταί", "corr" => "συνεχίζονται" }], line.annotations["corrections"]
  end

  def test_an_unattached_footnote_rides_the_page_s_last_line
    assert_equal ["ϑ"], passage(RHET, "331.23").annotations["page_footnotes"]
  end

  def test_document_metadata_names_the_edition_twin_quality_and_date
    metadata = parsed(MICHAEL).metadata
    assert_equal "Michael", metadata["author"]
    assert_equal "M. Hayduck", metadata["editor"]
    assert_equal 1904, metadata["edition_year"]
    assert_equal "urn:cts:greekLit:tlg4034.tlg005.1st1K-grc1", metadata["twin"]
    assert_equal "cts:tlg0086.tlg015", metadata["comments_on"]
    assert_equal "corrected-ocr", metadata["text_nature"]
    assert_match(/Gemini/, metadata["ocr_note"])
    assert_equal({ "not_before" => 1100, "not_after" => 1150, "class" => "composition" },
                 metadata["date"].slice("not_before", "not_after", "class"))
    assert_equal "Michael, In librum de animalium incessu commentarium (CAG XXII.2)", parsed(MICHAEL).title
  end

  def test_the_latin_version_is_dated_by_its_printing_and_the_anonymous_fragment_is_undated
    assert_equal "lat", parsed(LATIN).language
    assert_equal({ "not_before" => 1558, "not_after" => 1558, "class" => "edition" },
                 parsed(LATIN).metadata["date"].slice("not_before", "not_after", "class"))
    refute parsed(RHET).metadata.key?("date"), "the anonymous Rhetoric fragment's date is left open"
    assert_equal "urn:cts:greekLit:tlg4026.tlg003.1st1K-grc1", parsed(RHET).metadata["twin"],
                 "a twin upstream did not collate is named from the verified table"
  end

  def test_the_fixture_lines_are_all_taken
    assert_equal 100, parsed(RHET).count
    assert_equal 129, parsed(LATIN).count
    assert_equal 346, parsed(MICHAEL).count
  end

  def test_the_provenance_lists_are_skipped_by_rule
    skips = adapter.discovery_skips(FIXTURES)
    assert_equal 1, skips.skipped_by_rule
    assert_match(/cag-21-2-bracketed-folios.*not text/, skips.notes.first)
  end

  def test_a_file_whose_edition_urn_is_not_its_name_is_refused
    Dir.mktmpdir do |dir|
      source = File.join(FIXTURES, "tei", "tlg4026", "tlg003", "tlg4026.tlg003.humanitext-grc1.xml")
      target = File.join(dir, "tei", "tlg4026", "tlg003", "tlg4026.tlg003.humanitext-grc2.xml")
      FileUtils.mkdir_p(File.dirname(target))
      FileUtils.cp(source, target)
      ref = adapter.discover(dir).first
      assert_raises(Nabu::ParseError) { adapter.parse(ref) }
    end
  end
end
