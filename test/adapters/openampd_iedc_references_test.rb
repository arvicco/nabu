# frozen_string_literal: true

require "test_helper"
require "json"

# Nabu::Adapters::OpenampdIedcReferences: the Middle Persian documents
# OpenAMPD edits and the Invisible East catalogue describes are the same
# objects, cited by the same sigla ("Tab. 21", "Berk. 22"; Berlin's
# documents as "Berlin 15" in OpenAMPD and "Berl. 15" in the catalogue).
# After an openampd load, each edited document gains a reference edge to
# the catalogue record of the same object.
class OpenampdIedcReferencesTest < Minitest::Test
  include StoreTestDB

  OPENAMPD = Nabu::TestSupport.fixtures("openampd")

  def setup
    @catalog = store_test_db
    @journal = Nabu::Store::LinksJournal.migrate!(Nabu::Store::LinksJournal.connect("sqlite::memory:"))
    seed_openampd
    # The catalogue's own records for objects the fixture edits (shelfmarks
    # verbatim from the IEDC dump of 2026-06-01), one for an object it does
    # not (a Penn Museum ostracon), and a Berkeley document with a gloss.
    seed_iedc("IEDC1002" => "Tab. 21", "IEDC1089" => "Berl. 15", "IEDC1097" => "Berl. 24",
              "IEDC1266" => "PM 37-33-42 (field no. CT-135/6)", "IEDC1046" => "Berk. 230 (= Tehran I)")
  end

  def teardown
    @journal.disconnect
  end

  def source_id(slug)
    @catalog[:sources].where(slug: slug).get(:id) ||
      @catalog[:sources].insert(slug: slug, name: slug, adapter_class: "X", license_class: "nc")
  end

  # The fixture documents as the adapter parses them (their real headers).
  def seed_openampd
    adapter = Nabu::Adapters::Openampd.new
    adapter.discover(File.join(OPENAMPD, "canonical")).each do |ref|
      document = adapter.parse(ref)
      next if document.nil?

      insert_document("openampd", document.urn, document.metadata)
    end
  end

  def seed_iedc(records)
    records.each do |uri, shelfmark|
      insert_document("iedc", "urn:nabu:iedc:#{uri.downcase}", { "uri" => uri, "shelfmark" => shelfmark })
    end
  end

  def insert_document(slug, urn, metadata)
    @catalog[:documents].insert(source_id: source_id(slug), urn: urn, title: urn, language: "pal",
                                content_sha256: "x", revision: 1, metadata_json: JSON.generate(metadata))
  end

  def producer = Nabu::Adapters::Openampd.reference_producer(catalog: @catalog, journal: @journal)

  def edges = @journal[:links].where(kind: "reference").order(:from_urn).select_map(%i[from_urn to_urn detail])

  def test_each_edited_document_reaches_the_catalogue_record_of_the_same_object
    result = producer.run("openampd")
    pairs = edges.map { |from, to, _| [from, to] }
    assert_includes pairs, ["urn:nabu:openampd:MP1024", "urn:nabu:iedc:iedc1002"], "Tab. 21 = Tab. 21"
    assert_includes pairs, ["urn:nabu:openampd:MP0415", "urn:nabu:iedc:iedc1089"], "Berlin 15 = Berl. 15"
    assert_equal 2, pairs.size, "Berlin 24 carries no text line (skipped by rule, never loaded); the " \
                                "other fixture documents have no catalogue record here"
    assert_equal 2, result.edges_written
    detail = edges.find { |from, _, _| from.end_with?("MP0415") }.last
    assert_includes detail, "Berlin 15"
    assert_includes detail, "Berl. 15"
  end

  def test_an_unmatched_document_is_counted_never_guessed
    result = producer.run("openampd")
    documents = @catalog[:documents].where(source_id: source_id("openampd")).count
    assert_equal documents - 2, result.skipped_unmatched
  end

  def test_a_parenthetical_gloss_on_a_shelfmark_does_not_hide_its_siglum
    assert_equal Nabu::Adapters::OpenampdIedcReferences.key("Berk. 230"),
                 Nabu::Adapters::OpenampdIedcReferences.key("Berk. 230 (= Tehran I)")
    refute_equal Nabu::Adapters::OpenampdIedcReferences.key("Berlin 30a"),
                 Nabu::Adapters::OpenampdIedcReferences.key("Berl. 30")
  end

  def test_a_rerun_supersedes_the_prior_run
    producer.run("openampd")
    second = producer.run("openampd")
    assert_equal 1, second.superseded_runs
    assert_equal 2, second.superseded_edges
    assert_equal 2, second.edges_written
  end

  def test_the_adapter_declares_the_reference_pass
    assert_predicate Nabu::Adapters::Openampd, :reference_edges?
    assert_instance_of Nabu::Adapters::OpenampdIedcReferences, producer
  end
end
