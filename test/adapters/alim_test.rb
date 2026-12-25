# frozen_string_literal: true

require "test_helper"

# ALIM (Archivio della Latinità Italiana del Medioevo) adapter tests over
# real Solr records (test/fixtures/alim/README.md): three literary works
# (a prose ars dictaminis, a rhythmic lament, and the Proslogion — a TWIN of
# a held text, skipped by rule) and four charters (a dated one, a year
# range, a year "secondo l'anno romano", an undated one with print-page
# numbers in its text).
class AlimTest < Minitest::Test
  include AdapterConformance

  FIXTURES = File.expand_path("../fixtures/alim", __dir__)
  URN = "urn:nabu:alim"

  def conformance_adapter = Nabu::Adapters::Alim.new
  def conformance_workdir = FIXTURES
  def conformance_expected_source_id = "alim"

  def setup
    @adapter = Nabu::Adapters::Alim.new
  end

  def documents
    @documents ||= @adapter.discover(FIXTURES).to_h { |ref| [ref.id, @adapter.parse(ref)] }
  end

  def document(id) = documents.fetch("#{URN}:#{id}")

  def test_manifest
    manifest = Nabu::Adapters::Alim.manifest
    assert_equal "alim", manifest.id
    assert_equal "nc", manifest.license_class
    assert_match(/CC BY-NC/, manifest.license)
  end

  def test_twins_of_held_texts_skip_by_rule_and_are_named
    ids = @adapter.discover(FIXTURES).map(&:id).sort
    assert_equal %w[10015 11245 13585 188 20532 9924].map { "#{URN}:#{_1}" }.sort, ids
    skips = @adapter.discovery_skips(FIXTURES)
    assert_equal 3, skips.skipped_by_rule, "the twin and the two records served without text"
    assert_equal 0, skips.unrecognized
    assert(skips.notes.any? { |note| note.include?("AgoraBook_316") && note.include?("corpus-corporum:10631") })
  end

  # Upstream serves a few records with no text at all: a work with no
  # html_content_t field (AgoraBook_13317, Pier della Vigna, "De tua
  # prudentia") and charters whose text_content_t is only whitespace
  # (AgoraBook_12619, Codex diplomaticus Cavensis 9, no. 64). They are
  # skipped by rule and named, never quarantined.
  def test_records_served_without_text_skip_by_rule_and_are_named
    ids = @adapter.discover(FIXTURES).map(&:id)
    refute_includes ids, "#{URN}:13317"
    refute_includes ids, "#{URN}:12619"
    notes = @adapter.discovery_skips(FIXTURES).notes
    assert_includes notes, "AgoraBook_13317: upstream serves the record without text"
    assert_includes notes, "AgoraBook_12619: upstream serves the record without text"
  end

  def test_the_twin_table_names_a_held_urn_for_every_entry
    twins = Nabu::Adapters::Alim::TWINS
    assert_equal 30, twins.size
    assert(twins.values.all? { |held| held.start_with?("urn:nabu:corpus-corporum:", "urn:nabu:openmgh:") })
  end

  def test_a_charter_is_one_document_with_one_passage_per_printed_line
    charter = document("20532")
    assert_equal "Codice diplomatico Verginiano, volume 4, documento n. 360", charter.title
    assert_equal "lat", charter.language
    assert_equal 55, charter.passages.size
    first = charter.passages.first
    assert_equal "#{URN}:20532:l1", first.urn
    assert_equal "+ In nomine Domini. Anno ab incarnatione domini nostri Iesu Christi", first.text
    assert_equal "+ Ego qui supra Andreas iudex (S).", charter.passages.last.text
    assert_equal({ "not_before" => 1157, "not_after" => 1157, "raw" => "1157" }, charter.metadata["date"])
    assert_equal "Avellino (AV)", charter.metadata["place"]
    assert_equal "Codice diplomatico Verginiano - 04", charter.metadata["collection"]
    assert_equal "Fonti documentarie", charter.metadata["genre"]
  end

  def test_charter_dates_ranges_reckonings_and_the_unknown
    assert_equal({ "not_before" => 942, "not_after" => 943, "raw" => "942-943" }, document("10015").metadata["date"])
    assert_equal({ "not_before" => 1195, "not_after" => 1195, "raw" => "1195, secondo l'anno romano" },
                 document("13585").metadata["date"])
    refute document("11245").metadata.key?("date"), "Data sconosciuta mints no date"
  end

  # The prose forms of the 2026-12-24 period_s census (values verbatim).
  def test_the_census_prose_dates
    date = ->(raw) { Nabu::Adapters::Alim.charter_date(raw)&.values_at("not_before", "not_after") }
    assert_equal [1165, 1165], date.call("22 febbraio 1165")
    assert_equal [1182, 1182], date.call("Aprile 1182")
    assert_equal [1200, 1200], date.call("verso il 1200")
    assert_equal [1001, 1100], date.call("sec. XI")
    assert_equal [1001, 1100], date.call("XI secolo")
    assert_equal [911, 915], date.call("915-911")
    assert_nil date.call("prima del 1182")
    assert_nil date.call("11..")
    assert_nil date.call("incerta")
  end

  def test_print_page_numbers_in_a_charter_ride_the_page_annotation
    charter = document("10015")
    assert_equal 78, charter.passages.size
    refute(charter.passages.any? { |p| p.text.match?(/\A\d+\z/) })
    assert_equal "131", charter.passages.first.annotations["page"]
    assert_equal "137", charter.passages.last.annotations["page"]
  end

  def test_a_work_is_one_document_with_one_passage_per_edition_page
    work = document("188")
    assert_equal "Carmen de Ambrosio grammatico", work.title
    assert_equal(%w[p468 p469 p470 p471 p472 p473], work.passages.map { _1.urn.split(":").last })
    assert_match(/\A1\. In nomine Domini dicam, vos audite, Vestro bono proferam <vobis> quicquid scite;/,
                 work.passages.first.text)
    refute_includes work.passages.first.text, "<PRE>", "the HTML generation residue is not text"
    assert_equal({ "not_before" => 1201, "not_after" => 1300, "raw" => "XIII", "class" => "composition" },
                 work.metadata["date"])
    refute work.metadata.key?("author"), "upstream's Anonimo is its no-author marker"
    assert_equal "Poesia lirica", work.metadata["genre"]
    assert_equal "Versi", work.metadata["form"]
  end

  def test_block_boundaries_separate_words_in_a_prose_work
    work = document("9924")
    assert_equal "Thomasinus Armannini", work.metadata["author"]
    assert_equal 8, work.passages.size
    first = work.passages.first.text
    assert_includes first, "dicitur microcosmus Sunt nonulli"
    assert_includes first, "DIFFINICIO DICTAMINIS Dictamen est"
    refute work.metadata.key?("date"), "no period on the record"
    assert_equal "Epistolografia", work.metadata["genre"]
  end
end
