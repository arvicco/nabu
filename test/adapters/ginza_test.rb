# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# Nabu::Adapters::Ginza: the Left Ginza (books 1–3) in the Berlin Academy's
# digital edition (B. Burtea), the critical text in Latin transliteration
# with its apparatus, and the German translation as a sibling keyed by the
# same Petermann page and line. Fixture: both files trimmed to whole pages
# (text: 1, 34, 38, 91, 107, 110; translation the same and 111, 137), the
# glossaries to the entries those pages name.
class GinzaTest < Minitest::Test
  include AdapterConformance
  include StoreTestDB

  FIXTURES = Nabu::TestSupport.fixtures("ginza")
  URN = "urn:nabu:ginza:smala"
  DE = "urn:nabu:ginza:smala-de"

  def adapter = Nabu::Adapters::Ginza.new(translations: true)
  def conformance_adapter = adapter
  def conformance_workdir = FIXTURES
  def conformance_expected_source_id = "ginza"

  def parsed(urn)
    adapter.parse(adapter.discover(FIXTURES).find { |ref| ref.id == urn })
  end

  def passage(document, suffix)
    document.passages.find { |p| p.urn == "#{document.urn}:#{suffix}" }
  end

  def test_manifest_quotes_both_licence_statements
    manifest = adapter.manifest
    assert_equal "attribution", manifest.license_class
    assert_match(/Creative Commons Lizenz CC-BY 4\.0/, manifest.license)
    assert_match(/MIT/, manifest.license)
    assert_match(/Bearbeitet von Bogdan Burtea/, manifest.credit)
  end

  def test_discover_yields_the_text_and_the_german_sibling
    refs = adapter.discover(FIXTURES).to_a
    assert_equal [URN, DE], refs.map(&:id)
    assert_equal "translation", refs.last.metadata["kind"]
  end

  def test_without_the_translations_posture_only_the_text_is_discovered
    assert_equal [URN], Nabu::Adapters::Ginza.new.discover(FIXTURES).map(&:id)
  end

  def test_the_lemma_text_is_addressed_by_petermann_page_and_line
    document = parsed(URN)
    assert_equal "myz", document.language
    first = document.passages.first
    assert_equal "#{URN}:1.1", first.urn
    assert_equal "mšaba marai", first.text, "the lemma only — the readings stay out of the text"
    assert_equal({ "page" => "1", "line" => "1" }, first.annotations.slice("page", "line"))
    assert_equal "bliba šalma", passage(document, "1.2").text
  end

  def test_a_doubled_line_break_is_one_line
    document = parsed(URN)
    page = document.passages.select { |p| p.annotations["page"] == "34" }
    assert_equal 24, page.size
    assert passage(document, "34.17").text.start_with?("qaiim hazin nišma pahta qaria")
  end

  def test_the_apparatus_rides_as_an_annotation_with_sigla
    first = parsed(URN).passages.first
    apparatus = first.annotations.fetch("apparatus")
    outer = apparatus.find { |entry| entry["lemma"] == "mšaba marai" }
    assert_equal [{ "witnesses" => %w[D G K S], "cause" => "omission" }], outer["readings"]
    inner = apparatus.find { |entry| entry["lemma"] == "marai" }
    assert_equal [{ "witnesses" => %w[E], "cause" => "transposition", "text" => "mara" }], inner["readings"]
  end

  def test_a_lemma_opening_with_a_line_break_is_recorded_on_that_line
    line = passage(parsed(URN), "91.18")
    assert_match(/\As-+a\z/, line.text)
    entry = line.annotations.fetch("apparatus").first
    assert_equal line.text, entry["lemma"]
    assert_equal %w[E], entry["readings"].first["witnesses"]
  end

  def test_named_terms_people_and_places_ride_the_entities_layer_with_the_glossary_label
    document = parsed(URN)
    names = document.passages.flat_map { |p| p.annotations.fetch("entities", []) }
    term = names.find { |n| n["ref"] == "ed_a2b_w3v_t5b" }
    assert_equal({ "type" => "term", "text" => "mšaba marai", "key" => "mšaba marai", "ref" => "ed_a2b_w3v_t5b" }, term)
    assert(names.any? { |n| n["type"] == "place" && n["key"] })
    assert(names.any? { |n| n["type"] == "person" && n["key"] })
    assert(names.all? { |n| (n.keys - Nabu::Store::EntityIndex::FIELDS).empty? })
  end

  def test_the_text_lines_carry_the_translations_part_and_chapter
    document = parsed(URN)
    assert_equal({ "part" => "1", "chapter" => "1" }, passage(document, "1.6").annotations.slice("part", "chapter"))
    assert_equal "1", passage(document, "38.17").annotations["part"], "the colophon closes part one"
    assert_equal "2", passage(document, "38.18").annotations["part"]
  end

  def test_the_german_translation_pairs_by_the_same_page_and_line
    document = parsed(DE)
    assert_equal "deu", document.language
    assert_equal "translation", document.metadata["kind"]
    assert_equal "Bogdan Burtea", document.metadata["translator"]
    assert_equal "Gepriesen sei mein Herr", passage(document, "1.1").text
    text_suffixes = parsed(URN).passages.map { |p| p.urn.delete_prefix("#{URN}:") }
    de_suffixes = document.passages.map { |p| p.urn.delete_prefix("#{DE}:") }
    assert_equal [], text_suffixes - de_suffixes, "every text line of these pages has its German line"
    assert_includes de_suffixes, "137.12", "the translation runs past the edited text"
  end

  def test_the_text_is_dated_by_its_lead_manuscript
    date = parsed(URN).metadata.fetch("date")
    assert_equal 1560, date["not_before"]
    assert_equal 1560, date["not_after"]
    assert_equal "artifact", date["class"]
    assert_match(/Code Sabéen 1/, date["raw"])
    assert_nil parsed(DE).metadata["date"]
  end

  def test_the_other_data_files_are_rule_skips
    skips = adapter.discovery_skips(FIXTURES)
    assert_equal 6, skips.skipped_by_rule
    assert(skips.notes.any? { |note| note.start_with?("public/data/ginza_smala_notes_de.xml") })
    assert(skips.notes.any? { |note| note.include?("glossary_terms") })
  end

  def test_a_missing_data_dir_discovers_nothing
    Dir.mktmpdir { |dir| assert_empty adapter.discover(dir).to_a }
  end

  def test_loads_idempotently_into_the_store
    catalog = store_test_db
    source = Nabu::Store::Source.create(slug: "ginza", name: "Ginza", adapter_class: "Nabu::Adapters::Ginza",
                                        license_class: "attribution")
    first = Nabu::Store::Loader.new(db: catalog, source: source).load_from(adapter, workdir: FIXTURES, full: true)
    assert_equal 2, first.added
    assert_equal 0, first.errored
    second = Nabu::Store::Loader.new(db: catalog, source: source).load_from(adapter, workdir: FIXTURES, full: true)
    assert_equal 2, second.skipped, "a byte-identical reload skips every document"
    assert_equal [1], catalog[:passages].distinct.select_map(:revision)
  end

  def test_the_registry_row_declares_the_german_sibling
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["ginza"]
    assert_equal Nabu::Adapters::Ginza, entry.adapter_class
    assert entry.translations
    assert_equal URN, Nabu::Query::SiblingFamilies.from_registry(registry).match(DE).work
  end

  def test_the_fetch_is_a_sparse_clone_of_the_data_dir
    assert_includes Nabu::Adapters::Ginza::SPARSE_PATHS, "public/data"
    assert_includes Nabu::Adapters::Ginza::SPARSE_PATHS, "LICENSE"
  end
end
