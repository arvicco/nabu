# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "digest"

# Nabu::Adapters::Mhdbdb — the Mittelhochdeutsche Begriffsdatenbank's TEI
# repository (Zenodo 23153903, CC BY-NC-SA 4.0): 667 Middle High German
# texts, every word lemmatized and linked into the concept system.
# Fixtures: Parzival, Nibelungenlied C and the Wenzelsbibel (verse, stanzas,
# pages and columns), Eckhart's Von der Abgeschiedenheit (prose), one
# restricted text's header, the referenced lexicon entries, three rows of
# the working table and the two rejected-grain specimens.
class MhdbdbTest < Minitest::Test
  include AdapterConformance
  include StoreTestDB

  FIXTURES = Nabu::TestSupport.fixtures("mhdbdb")
  ZIP_URL = "https://zenodo.org/api/records/23153903/files/DigitalHumanitiesCraft/mhdbdb-tei-only-v1.1.0.zip/content"
  ABG = "urn:nabu:mhdbdb:abg"
  NLC = "urn:nabu:mhdbdb:nlc"
  PZ = "urn:nabu:mhdbdb:pz"
  WZB = "urn:nabu:mhdbdb:wzb"

  def conformance_adapter = Nabu::Adapters::Mhdbdb.new

  def conformance_workdir = FIXTURES

  def conformance_expected_source_id = "mhdbdb"

  def adapter = conformance_adapter

  def test_one_document_per_unrestricted_text_by_sigle
    assert_equal [ABG, NLC, PZ, WZB], adapter.discover(FIXTURES).map(&:id)
  end

  def test_the_restricted_text_and_the_rejected_grains_are_counted_skips
    skips = adapter.discovery_skips(FIXTURES)
    assert_equal 3, skips.skipped_by_rule
    assert_equal 0, skips.unrecognized
    assert(skips.notes.any? { |note| note.start_with?("tei/HUB1.tei.xml: <availability status=\"restricted\">") })
    assert_includes skips.notes.join("\n"), "data/: 1 × pre-built search index"
    assert_includes skips.notes.join("\n"), "api/texts/: 1 × per-text JSON record"
  end

  def test_verse_lines_cite_stanza_and_line
    document = parse(NLC)
    assert_equal "gmh", document.language
    assert_equal "Nibelungenlied [NLC]", document.title
    urns = document.passages.map(&:urn)
    assert_equal ["#{NLC}:h_1", "#{NLC}:1.1", "#{NLC}:1.2"], urns.first(3)
    assert_equal "#{NLC}:2.4", urns.last
    assert_equal 9, urns.size
    assert_equal "uns ist in alten maeren wunders vil geseit", document.passages[1].text
    assert_equal "von heleden lobebaeren, von grôzer arebeit:", document.passages[2].text
    assert_equal "numbered", document.metadata["citation"]
  end

  def test_parzival_cites_dreissiger_and_line
    document = parse(PZ)
    assert_equal "Wolfram von Eschenbach: Parzival [PZ]", document.title
    assert_equal (1..8).map { |line| "#{PZ}:1.#{line}" }, document.passages.map(&:urn)
    assert_equal "ist zwîvel herzen nâchgebûr,", document.first.text
  end

  def test_prose_lines_cite_page_and_line
    document = parse(ABG)
    urns = document.passages.map { |passage| passage.urn.delete_prefix("#{ABG}:") }
    assert_equal %w[400.h_1 400.h_2 400.h_3 400.h_4 400.h_5], urns.first(5)
    assert_equal (1..10).map { |line| "401.#{line}" } + ["402.1"], urns.drop(5)
    assert_equal "von abegescheidenheit", document.first.text
    assert_equal "page", document.metadata["citation"]
  end

  # The Wenzelsbibel: page + column + line, and an unnumbered <l> is no
  # line — the <lb> lines inside it are.
  def test_pages_and_columns_and_a_transparent_unnumbered_line
    document = parse(WZB)
    urns = document.passages.map { |passage| passage.urn.delete_prefix("#{WZB}:") }
    assert_equal %w[1r.a.1 1r.a.2 1r.a.3 1r.a.4], urns.first(4)
    assert_includes urns, "2r.b.37"
    assert_equal %w[2v.a.1 2v.a.2 2v.b.1 2v.b.2], urns.last(4)
    assert_equal "page-column", document.metadata["citation"]
    assert_equal "GENESIS", document.passages[-2].text
    assert_equal "CC BY-NC-SA 3.0 AT", document.metadata["licence"]
    assert_equal %w[gmh la cs], document.metadata["languages"]
  end

  def test_tokens_carry_lemma_pos_sense_and_concepts
    tokens = parse(PZ).first.annotations["tokens"]
    assert_equal({ "form" => "zwîvel", "lemma" => "zwîvel", "lemma_id" => "lemma_7939", "pos" => "NOM",
                   "sense" => "lemma_7939_sense_13020",
                   "concepts" => %w[22641000 22702090 22702110 22704020 22920000] }, tokens[1])
    assert_equal "sîn", tokens.first["lemma"], "the lemma is the lexicon orth, not the form"
    unlemmatized = parse(NLC).first.annotations["tokens"].first
    assert_equal({ "form" => "i" }, unlemmatized)
  end

  def test_metadata_mines_the_header
    meta = parse(PZ).metadata
    assert_equal "PZ", meta["sigle"]
    assert_equal "work_147", meta["work_id"]
    assert_equal "Wolfram von Eschenbach", meta["author"]
    assert_equal({ "handschriftencensus" => "437", "GND" => "4108542-5", "wikidata" => "Q1247232" }, meta["ids"])
    assert_equal "Albert Leitzmann", meta.dig("edition", "editors").first
    assert_equal "Artusroman", meta["genres"]
    assert_equal 35, meta["tokens"]
    assert_equal 35, meta["lemmatized_tokens"]
  end

  def test_composition_dates_from_the_header_note_then_the_working_table
    assert_equal({ "not_before" => 1200, "not_after" => 1210, "class" => "composition",
                   "raw" => "Entstanden ca. 1200-1210." }, parse(PZ).metadata["date"])
    assert_equal({ "not_before" => 1190, "not_after" => 1200, "class" => "composition",
                   "raw" => "Datum von 1190 bis 1200, Abweichung 10", "quote" => "erschienen: 1180-1210" },
                 parse(NLC).metadata["date"])
  end

  def test_otherwise_the_edition_year_dates_the_text_as_edition
    assert_equal({ "not_before" => 1963, "not_after" => 1963, "class" => "edition", "raw" => "1963" },
                 parse(ABG).metadata["date"])
  end

  def test_every_genre_label_of_the_fixtures_folds_onto_a_house_class
    shipped = Nabu::Kinds.load(classes_path: File.expand_path("../../config/kind_classes.yml", __dir__),
                               map_path: File.expand_path("../../config/kind_map.yml", __dir__))
    { ABG => ["theology"], NLC => ["literary/narrative/epic"], PZ => ["literary/narrative/novel"],
      WZB => ["scripture"] }.each do |urn, classes|
      assert_equal classes, shipped.normalize("mhdbdb", parse(urn).metadata["genres"]), urn
    end
  end

  def test_loads_idempotently
    db = store_test_db
    source = Nabu::Store::Source.create(slug: "mhdbdb", name: "MHDBDB", adapter_class: "Nabu::Adapters::Mhdbdb",
                                        license_class: "nc")
    first = Nabu::Store::Loader.new(db: db, source: source).load_from(adapter, workdir: FIXTURES)
    assert_equal [4, 0], [first.added, first.errored]
    passages = db[:passages].count
    second = Nabu::Store::Loader.new(db: db, source: source).load_from(adapter, workdir: FIXTURES)
    assert_equal [0, 4], [second.errored, second.skipped]
    assert_equal passages, db[:passages].count
    assert_equal [1], db[:passages].distinct.select_map(:revision)
  ensure
    db&.disconnect
  end

  def test_fetch_verifies_the_pin_and_unpacks_the_stripped_tree
    body = stub_zip_body
    stub_request(:get, ZIP_URL).to_return(status: 200, body: body)
    Dir.mktmpdir do |workdir|
      instance = Nabu::Adapters::Mhdbdb.new(pin: Digest::SHA256.hexdigest(body))
      assert_equal Digest::SHA256.hexdigest(body), instance.fetch(workdir).sha
      assert_equal [ABG, NLC, PZ, WZB], instance.discover(workdir).map(&:id), "the single top directory is stripped"
    end
  end

  def test_fetch_aborts_on_a_pin_miss_with_the_tree_untouched
    stub_request(:get, ZIP_URL).to_return(status: 200, body: stub_zip_body)
    Dir.mktmpdir do |workdir|
      error = assert_raises(Nabu::FetchError) { Nabu::Adapters::Mhdbdb.new.fetch(workdir) }
      assert_match(/sha256 pin/, error.message)
      assert_empty Dir.children(workdir)
    end
  end

  def test_registry_entry_agrees_with_the_manifest
    entry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))["mhdbdb"]
    refute_nil entry
    assert_equal "Nabu::Adapters::Mhdbdb", entry.adapter_class_name
    assert_equal "nc", entry.manifest.license_class
    assert_equal "silver", entry.lemma_tier
    assert_equal "manual", entry.sync_policy
  end

  private

  def parse(urn)
    ref = adapter.discover(FIXTURES).find { |candidate| candidate.id == urn } || flunk("no ref #{urn}")
    adapter.parse(ref)
  end

  # A zip shaped like the deposit: one top directory holding the tree.
  def stub_zip_body
    Dir.mktmpdir do |dir|
      top = File.join(dir, "mhdbdb-tei-only-32e569d")
      FileUtils.mkdir_p(top)
      Dir.children(FIXTURES).reject { |name| %w[README.md manifest.yml].include?(name) }.each do |name|
        FileUtils.cp_r(File.join(FIXTURES, name), top)
      end
      zip_path = File.join(dir, "mhdbdb.zip")
      Nabu::Shell.run("zip", "-q", "-r", zip_path, "mhdbdb-tei-only-32e569d", chdir: dir)
      return File.binread(zip_path)
    end
  end
end
