# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "yaml"
require "digest"

# meroitic-griffith adapter tests: Griffith's Meroitic readings (1911–1925)
# as transcribed by the Meroitic project (github.com/MikeKovetsky/meroitic,
# CC BY 4.0 on the data). Fixtures are whole JSONL rows cut verbatim from
# the pinned commit, one specimen of the licence carve-out grain beside
# them (test/fixtures/meroitic-griffith/README.md).
class MeroiticGriffithTest < Minitest::Test
  include AdapterConformance
  include StoreTestDB

  FIXTURES = File.join(Nabu::TestSupport.fixtures("meroitic-griffith"), "tree")
  KLASS = Nabu::Adapters::MeroiticGriffith
  BASE = "urn:nabu:meroitic-griffith"
  IDS = %w[faras-1 faras-44 jea11-bo1 jea11-fo1 jea4-1003 karanog-1 meroe-23 meroe-24 mi-3 mi-6 mi-39
           mi-91a mi-91c mi-131 mi-133 shablul-1].freeze

  def conformance_adapter = KLASS.new
  def conformance_workdir = FIXTURES
  def conformance_expected_source_id = "meroitic-griffith"

  def document(id)
    @documents ||= KLASS.new.discover(FIXTURES).to_h { |ref| [ref.id, KLASS.new.parse(ref)] }
    @documents.fetch("#{BASE}:#{id}")
  end

  def test_manifest_is_attribution_and_credits_griffith_and_the_transcribers
    manifest = KLASS.manifest
    assert_equal "attribution", manifest.license_class
    assert_match(/CC BY 4\.0/, manifest.license)
    assert_match(/Kovetsky/, manifest.license)
    # The machine-reading caveat is the source credit: every document and
    # passage card prints it.
    assert_match(/language model/, manifest.credit)
    assert_match(/Griffith/, manifest.credit)
  end

  def test_one_document_per_open_inscription
    assert_equal(IDS.map { |id| "#{BASE}:#{id}" }.sort, KLASS.new.discover(FIXTURES).map(&:id).sort)
  end

  def test_discover_of_an_unfetched_workdir_yields_nothing
    Dir.mktmpdir { |dir| assert_empty KLASS.new.discover(dir).to_a }
  end

  # The licence's carve-out (FHN readings quoted as ground truth in
  # pilot.jsonl), the catalogue joined for metadata and the licence text
  # are not documents: each is skipped by rule and counted.
  def test_the_carve_out_and_the_support_files_are_skipped_by_rule
    skips = KLASS.new.discovery_skips(FIXTURES)
    assert_equal 0, skips.unrecognized, skips.notes.inspect
    assert_equal 3, skips.skipped_by_rule, skips.notes.inspect
    assert(skips.notes.any? do |note|
      note.start_with?("pilot/pilot.jsonl: skipped by rule") && note.include?("carve-out")
    end)
    assert(skips.notes.any? { |note| note.start_with?("index/inscriptions.jsonl: skipped by rule") })
    assert(skips.notes.any? { |note| note.start_with?("licence/LICENSE-DATA.md: skipped by rule") })
  end

  # The text is upstream's uniform corpus spelling; Griffith's own letters
  # and marks ride beside it.
  def test_a_whole_inscription_is_one_passage_in_the_corpus_spelling
    karanog = document("karanog-1")
    assert_equal "xmr", karanog.language
    assert_equal ["#{BASE}:karanog-1:text"], karanog.map(&:urn)
    assert_equal "woSi Sore yi mnps ameyeqowi msX........terikelowi Srbiye tdxelowi ato mXe bSiXeto at mXe bSxrto",
                 karanog.first.text
    assert_match(/\A\(1\)wosi : \(2\)sore : yi/, karanog.metadata["griffith_text"])
  end

  # The ostraca and the Akinidad stela carry their lines: one passage each.
  def test_line_numbered_texts_are_one_passage_per_line
    stela = document("jea4-1003")
    assert_equal 42, stela.size
    assert_equal "#{BASE}:jea4-1003:1", stela.first.urn
    assert_equal "amnirens qoreli kdweli yitnidebxel qoreyi akinidd", stela.first.text
    ostracon = document("jea11-fo1")
    assert_equal(%w[1 2 3 4 5], ostracon.map { |p| p.urn.split(":").last })
    assert_equal "mlewos winqerems abelte mn arbte", ostracon.first.text
  end

  # Every document states, in its own metadata, that its text is a machine
  # reading never proofread, with upstream's measured accuracy for its set.
  def test_every_document_declares_the_machine_reading
    IDS.each do |id|
      metadata = document(id).metadata
      assert_includes %w[uncorrected-ocr machine-htr], metadata["text_nature"], id
      assert_match(/language model/, metadata["text_note"], id)
    end
    assert_equal "machine-htr", document("karanog-1").metadata["text_nature"], "hand copies"
    assert_match(/97\.7%/, document("karanog-1").metadata["text_note"])
    assert_equal "uncorrected-ocr", document("mi-3").metadata["text_nature"], "printed type"
    assert_match(/95\.6%/, document("mi-3").metadata["text_note"])
    assert_match(/373 of 382/, document("faras-1").metadata["text_note"])
  end

  def test_the_document_carries_griffiths_edition_and_numbers
    mi = document("mi-3")
    assert_equal "Griffith, Meroitic Inscriptions I, no. 3 (REM 0003)", mi.title
    metadata = mi.metadata
    assert_equal "Meroitic Inscriptions I (Griffith 1911)", metadata["edition"]
    assert_equal "archaeologicals19egyp", metadata["archive_item"]
    assert_equal "3", metadata["griffith_no"]
    assert_equal "0003", metadata["rem"]
    assert_equal "REM 0003", metadata["inscription_id"]
    assert_equal "mi1a", metadata["set"]
    assert_equal "Griffith, Karanòg (1911), Shablûl no. 1", document("shablul-1").title
    assert_equal "Faras 1 (REM 0501)", document("faras-1").title
    assert_equal "F.O. 1 (JEA 11, 1925)", document("jea11-fo1").title
    assert_nil document("meroe-23").metadata["rem"], "an empty REM column claims nothing"
  end

  # REM 0091 is three graffiti; the part letter keeps them apart.
  def test_a_lettered_rem_number_is_its_own_document
    assert_equal "iliNqo", document("mi-91a").first.text
    assert_equal "0091c", document("mi-91c").metadata["rem"]
  end

  # The site is Griffith's findspot, named verbatim; "Not stated" names none.
  def test_the_site_is_the_named_findspot
    assert_equal({ "ancient" => "Naga, temple of the lion-god" }, document("mi-6").metadata["place"])
    assert_equal({ "ancient" => "Karanog" }, document("karanog-1").metadata["place"])
    assert_equal({ "ancient" => "Hamadab, near Meroe City" }, document("jea4-1003").metadata["place"])
    assert_nil document("mi-131").metadata["place"]
    assert_equal "Not stated", document("mi-131").metadata["site"]
    assert_equal :place_only, Nabu::Store::TimelineBuilder::MetadataDates::SHAPES.fetch("meroitic-griffith")
  end

  # The project's catalogue classifies every inscription; the class rides
  # as the genre and folds on the kind axis.
  def test_the_catalogue_kind_is_the_genre_and_folds_in_the_kind_map
    assert_equal "funerary", document("karanog-1").metadata["genre"]
    assert_equal "graffito", document("mi-91a").metadata["genre"]
    assert_equal "document (ostracon, papyrus, wood, vessel)", document("jea11-bo1").metadata["genre"]
    assert_equal "royal or temple (stela, wall, cartouche, label)", document("jea4-1003").metadata["genre"]
    map = YAML.safe_load_file(File.expand_path("../../config/kind_map.yml", __dir__)).dig("sources",
                                                                                          "meroitic-griffith")
    assert_equal "genre", map["facet"]
    assert_equal "funerary", map.dig("map", "funerary")
    assert_equal "mark/graffito", map.dig("map", "graffito")
  end

  # The readers' free notes quote the closed modern editions in places
  # (third-party text the licence gives no rights in), so the field is
  # left out whole; Griffith's English rendering and the doubts ride.
  def test_the_readers_notes_are_not_carried
    IDS.each { |id| refute document(id).metadata.key?("notes"), id }
    assert_match(/\A\[O Wêsh! O Ashêri!\]/, document("faras-1").metadata["rendering"])
    assert_kind_of Array, document("jea11-fo1").metadata["doubts"]
  end

  def test_idempotent_two_parses_are_identical
    view = ->(doc) { [doc.title, doc.metadata, doc.map { |p| [p.urn, p.text, p.annotations] }] }
    ref = KLASS.new.discover(FIXTURES).find { |r| r.id.end_with?(":jea11-fo1") }
    assert_equal view.call(KLASS.new.parse(ref)), view.call(KLASS.new.parse(ref))
  end

  def test_fetch_downloads_the_pinned_files_and_verifies_them
    bodies = KLASS::FILES.to_h do |key, file|
      [key, File.binread(File.join(FIXTURES, key, file.fetch(:filename)))]
    end
    bodies.each { |key, body| stub_request(:get, KLASS::FILES.fetch(key).fetch(:url)).to_return(status: 200, body: body) }
    pins = bodies.transform_values { |body| Digest::SHA256.hexdigest(body) }
    Dir.mktmpdir do |dir|
      adapter = KLASS.new(pins: pins)
      adapter.fetch(dir)
      assert_equal 16, adapter.discover(dir).count
      assert_equal 0, adapter.discovery_skips(dir).unrecognized, "the fetch state files are not grains"
    end
  end

  def test_fetch_rejects_a_sha_drift_loudly
    KLASS::FILES.each_value { |file| stub_request(:get, file.fetch(:url)).to_return(status: 200, body: "{}\n") }
    Dir.mktmpdir do |dir|
      error = assert_raises(Nabu::FetchError) { KLASS.new.fetch(dir) }
      assert_match(/pin/, error.message)
      assert_empty Dir.glob("**/*.jsonl", base: dir), "a failed pin never writes a file"
    end
  end

  def test_loads_idempotently_into_the_store
    catalog = store_test_db
    source = Nabu::Store::Source.create(slug: "meroitic-griffith", name: "Meroitic Griffith",
                                        adapter_class: KLASS.name, license_class: "attribution")
    first = Nabu::Store::Loader.new(db: catalog, source: source).load_from(KLASS.new, workdir: FIXTURES, full: true)
    assert_equal 16, first.added
    assert_equal 0, first.errored
    passages = catalog[:passages].count
    assert_equal 13 + 42 + 5 + 2, passages, "13 whole texts + the stela's 42 lines + 5 and 2 ostracon lines"
    second = Nabu::Store::Loader.new(db: catalog, source: source).load_from(KLASS.new, workdir: FIXTURES, full: true)
    assert_equal 16, second.skipped
    assert_equal passages, catalog[:passages].count
  end
end
