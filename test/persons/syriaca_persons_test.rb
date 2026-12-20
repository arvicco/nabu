# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# Nabu::SyriacaPersons: Syriaca.org's person records → the "syriaca"
# person-index slice, each person's texts lane carrying the authority's
# works by them, resolved to the held syriac-corpus documents. All
# assertions run against the real whole files in test/fixtures/syriaca/.
class SyriacaPersonsTest < Minitest::Test
  include StoreTestDB

  FIXTURES = Nabu::TestSupport.fixtures("syriaca")

  def persons(held: Nabu::SyriacaPersons::Held.empty)
    Nabu::SyriacaPersons.each_person(FIXTURES, held: held).to_a
  end

  def person(id, **)
    persons(**).find { |p| p.person_id == id } || flunk("fixture person #{id} not derived")
  end

  def key(name) = Nabu::Pleiades.name_key(name)

  def held_document(urn:, work: nil, parents: [], author: nil, title: "t")
    Nabu::SyriacaPersons::Held::Document.new(urn: urn, title: title, work: work, parents: parents, author: author)
  end

  def test_aphrahat_carries_both_scripts_his_dates_and_viaf
    aphrahat = person("10")
    assert_equal "Aphrahat", aphrahat.name
    assert_equal "ܐܦܪܗܛ", aphrahat.name_han, "the Syriac headword is the native-form lane"
    assert_equal 364, aphrahat.death_year
    assert_nil aphrahat.birth_year, "the birth element names a place, no date"
    assert_equal false, aphrahat.female
    assert_equal "http://viaf.org/viaf/37707408", aphrahat.refs, "deprecated VIAF source ids never ride"
    assert_equal({ "floruit" => "300–350" }, aphrahat.attributes)
  end

  def test_every_name_form_keys_in_every_script
    keys = person("10").name_keys
    assert_includes keys, key("Aphrahat")
    assert_includes keys, key("Aphrahat the Persian")
    assert_includes keys, key("Aphrahates")
    assert_includes keys, "ܐܦܪܗܛ"
    assert_includes keys, "افرهاط الفارسي"
  end

  def test_a_person_group_is_a_person_marked_group
    group = person("1211")
    assert_equal "Greek Doctors", group.name
    assert_equal "ܡܠܦܢܐ ܝܘܢܝܐ", group.name_han
    assert_equal({ "kind" => "group" }, group.attributes)
    assert_nil group.texts, "no work names the group as author"
  end

  def test_the_stray_non_numbered_file_is_skipped_by_rule
    assert_equal %w[10 1211], persons.map(&:person_id),
                 "data/persons/tei/test (a copy of record 10) is no record"
  end

  def test_works_read_both_collections_with_their_authors
    works = Nabu::SyriacaPersons.works(FIXTURES)
    assert_equal %w[1 604 8501 8503], works.map(&:id), "hagiography (604) and NHSL (1, 8501, 8503) merge"
    assert_equal "Julian Saba (text)", works.find { |w| w.id == "604" }.title
    assert_equal ["13"], works.find { |w| w.id == "604" }.authors
    assert_empty works.find { |w| w.id == "1" }.authors, "Genesis is anonymous"
  end

  def test_texts_list_the_authors_works_unheld_without_a_urn
    texts = person("10").texts
    assert_equal ["Demonstrations [work 8501]", "Demonstration 1: On Faith [work 8503]"], texts.map(&:publication)
    assert(texts.none?(&:urn), "nothing held")
  end

  def test_held_documents_resolve_by_own_work_then_by_parent
    held = Nabu::SyriacaPersons::Held.new([
                                            held_document(urn: "urn:nabu:syriac-corpus:1", work: "8503",
                                                          parents: ["8501"], author: "10")
                                          ])
    texts = person("10", held: held).texts
    assert_equal ["urn:nabu:syriac-corpus:1"] * 2, texts.map(&:urn),
                 "Demonstration 1 is held itself; the Demonstrations through their part"
  end

  def test_a_held_document_outside_the_authors_listed_works_rides_after_them
    held = Nabu::SyriacaPersons::Held.new([
                                            held_document(urn: "urn:nabu:syriac-corpus:9", work: "8869",
                                                          author: "10", title: "Letter")
                                          ])
    texts = person("10", held: held).texts
    assert_equal ["Demonstrations [work 8501]", "Demonstration 1: On Faith [work 8503]", "Letter"],
                 texts.map(&:publication)
    assert_equal "urn:nabu:syriac-corpus:9", texts.last.urn
  end

  def test_held_reads_the_catalogues_syriac_corpus_metadata
    db = store_test_db
    source = Nabu::Store::Source.create(slug: "syriac-corpus", name: "s", adapter_class: "TestAdapter",
                                        license_class: "attribution")
    document = Nabu::Document.new(
      urn: "urn:nabu:syriac-corpus:1", language: "syc", title: "Demonstration 1", canonical_path: "/x/1.xml",
      metadata: { "author_ref" => "http://syriaca.org/person/10", "work" => "http://syriaca.org/work/8503",
                  "parent_work_refs" => ["http://syriaca.org/work/8501"] }
    )
    document << Nabu::Passage.new(urn: "urn:nabu:syriac-corpus:1:1", language: "syc", text: "ܫܠܡܐ",
                                  text_normalized: "ܫܠܡܐ", sequence: 0)
    Nabu::Store::Loader.new(db: db, source: source).load([document], full: false)

    census = Nabu::SyriacaPersons::Producer.new(catalog: db).run("syriaca", workdir: FIXTURES)
    assert_equal 2, census.persons
    assert_equal 2, census.links
    assert_equal 2, census.resolved
    card = Nabu::Store::PersonIndex::Resolver.new(db, authority: "syriaca").person("10")
    assert_equal "urn:nabu:syriac-corpus:1", card.texts.last.urn
  end

  def test_producer_is_idempotent_and_declares_what_it_reads
    db = store_test_db
    producer = Nabu::SyriacaPersons::Producer.new(catalog: db)
    assert_equal "syriaca", producer.authority
    assert_equal ["syriac-corpus"], producer.reads_sources
    producer.run("syriaca", workdir: FIXTURES)
    first = [db[:person_index].where(authority: "syriaca").count,
             db[:person_index_names].where(authority: "syriaca").count,
             db[:person_index_texts].where(authority: "syriaca").count]
    producer.run("syriaca", workdir: FIXTURES)
    assert_equal first, [db[:person_index].where(authority: "syriaca").count,
                         db[:person_index_names].where(authority: "syriaca").count,
                         db[:person_index_texts].where(authority: "syriaca").count]
  end

  def test_producer_without_person_records_is_an_honest_noop
    Dir.mktmpdir do |dir|
      assert_nil Nabu::SyriacaPersons::Producer.new(catalog: store_test_db).run("syriaca", workdir: dir)
    end
  end

  def test_the_adapter_declares_the_person_producer_and_the_card_searches_the_authority
    assert Nabu::Adapters::Syriaca.person_index_producer?
    db = store_test_db
    Nabu::Adapters::Syriaca.person_index_producer(catalog: db).run("syriaca", workdir: FIXTURES)
    assert_includes Nabu::Store::PersonIndex::AUTHORITIES, "syriaca"
    result = Nabu::Query::Person.new(catalog: db).run("ܐܦܪܗܛ")
    refs = result.cards.map { |card| "#{card.authority}:#{card.person_id}" }
    assert_equal ["syriaca:10"], refs
    assert_equal "Aphrahat", Nabu::Query::Person.new(catalog: db).run("syriaca:10").cards.first.name
  end
end
