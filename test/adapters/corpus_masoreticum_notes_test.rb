# frozen_string_literal: true

require "test_helper"

# Nabu::Adapters::CorpusMasoreticumNotes — the corpus-masoreticum reference
# producer: each loaded Masorah note → kind=masorah edges to the held
# Leningrad verses (oshb) it is written on, kind=reference edges to every
# verse it cites; a pure function of the loaded notes, superseded per run.
class CorpusMasoreticumNotesTest < Minitest::Test
  include StoreTestDB

  SLUG = "corpus-masoreticum"
  BNF5 = "urn:nabu:corpus-masoreticum:bnf-departement-des-manuscrits-hebreu-5"

  def setup
    @catalog = store_test_db
    @journal = Nabu::Store::LinksJournal.migrate!(Nabu::Store::LinksJournal.connect("sqlite::memory:"))
    load_fixture(SLUG, Nabu::Adapters::CorpusMasoreticum)
    load_fixture("oshb", Nabu::Adapters::Oshb)
  end

  def teardown
    @journal.disconnect
  end

  def load_fixture(slug, klass)
    source = Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: klass.name, license_class: "attribution")
    Nabu::Store::Loader.new(db: @catalog, source: source)
                       .load_from(klass.new, workdir: Nabu::TestSupport.fixtures(slug), full: true)
  end

  def producer = Nabu::Adapters::CorpusMasoreticum.reference_producer(catalog: @catalog, journal: @journal)

  def edges(kind) = @journal[:links].where(kind: kind)

  # Every target the loaded notes carry, as the producer must write them.
  def expected_pairs(key)
    @catalog[:passages].join(:documents, id: :document_id).join(:sources, id: :source_id)
                       .where(slug: SLUG).select_map([Sequel[:passages][:urn], :annotations_json])
                       .flat_map do |urn, json|
                         Array(JSON.parse(json)[key]).filter_map { |target| [urn, target["urn"]] if target["urn"] }
                       end.uniq
  end

  def test_each_note_links_to_the_verse_it_is_on
    result = producer.run(SLUG, workdir: nil)
    assert_equal 135, result.notes
    pairs = edges("masorah").select_map(%i[from_urn to_urn])
    assert_equal expected_pairs("on").sort, pairs.sort
    mp = edges("masorah").where(from_urn: "#{BNF5}:2v.17").all
    assert_equal(["urn:nabu:oshb:gen:1.2"], mp.map { |edge| edge[:to_urn] })
    assert_equal "Masora parva · מרחפת · sourceUnique", mp.first[:detail]
    assert_nil mp.first[:score], "an upstream assertion, not a mined similarity"
  end

  def test_each_cited_verse_is_a_reference_edge
    producer.run(SLUG, workdir: nil)
    assert_equal expected_pairs("cites").sort, edges("reference").select_map(%i[from_urn to_urn]).sort
    cited = edges("reference").where(from_urn: "#{BNF5}:2v.32").select_map(:to_urn).sort
    assert_equal %w[urn:nabu:oshb:gen:1.1 urn:nabu:oshb:jer:26.1 urn:nabu:oshb:jer:27.1 urn:nabu:oshb:jer:28.1
                    urn:nabu:oshb:jer:49.34], cited
    assert(edges("reference").select_map(:detail).all? { |detail| detail.start_with?("cites ") })
  end

  def test_links_on_genesis_1_2_reach_its_notes_from_the_verse_side
    producer.run(SLUG, workdir: nil)
    on_verse = edges("masorah").where(to_urn: "urn:nabu:oshb:gen:1.2").select_map(:from_urn)
    assert_includes on_verse, "#{BNF5}:2v.17"
    assert_operator on_verse.size, :>=, 5, "the page's Mp and Mm notes on Gen 1:2"
  end

  def test_targets_outside_the_held_verses_are_counted_not_dropped
    result = producer.run(SLUG, workdir: nil)
    assert_operator result.unheld, :>, 0, "the trimmed oshb fixture holds Genesis 1 only"
    held = @catalog[:passages].where(urn: "urn:nabu:oshb:jer:26.1").count
    assert_equal 0, held
    refute_empty edges("reference").where(to_urn: "urn:nabu:oshb:jer:26.1").all, "minted, dangling but stable"
  end

  def test_rerun_supersedes_the_prior_run_and_rederives_the_same_edges
    first = producer.run(SLUG, workdir: nil)
    second = producer.run(SLUG, workdir: nil)
    assert_equal 1, second.superseded_runs
    assert_equal first.edges_written, second.superseded_edges
    assert_equal first.edges_written, second.edges_written
    assert_equal 0, second.edges_refreshed
  end
end
