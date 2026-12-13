# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "digest"

# The POMIC adapter: the Parsed Old and Middle Irish Corpus 0.1 (14 pinned
# .psd files on dias.ie). Fixtures are three real files trimmed tree-by-tree
# (test/fixtures/pomic/README.md). Fetch runs against WebMock stubs of the
# file URLs with the pins overridden to the stub bodies' own shas.
class PomicTest < Minitest::Test
  include AdapterConformance
  include StoreTestDB

  Klass = Nabu::Adapters::Pomic
  FIXTURES = Nabu::TestSupport.fixtures("pomic")
  PREFIX = "urn:nabu:pomic:"

  def conformance_adapter = Klass.new
  def conformance_workdir = FIXTURES
  def conformance_expected_source_id = "pomic"

  # --- manifest -----------------------------------------------------------------

  def test_manifest_quotes_the_corpus_pages_citation_request
    manifest = Klass.manifest
    assert_equal "pomic", manifest.id
    assert_equal "research_private", manifest.license_class
    assert_equal "penn-psd", manifest.parser_family
    assert_includes manifest.license, "No licence stated"
    assert_includes manifest.license, "\"If using this corpus for research purposes, please cite it as: Lash, " \
                                      "Elliott. 2014. The Parsed Old and Middle Irish Corpus (POMIC). Version 0.1.\""
    assert_includes manifest.credit, "Elliott Lash"
  end

  def test_every_text_has_a_pin_and_a_stable_url
    assert_equal Klass::TEXTS.keys, Klass::PINS.keys
    assert_equal 14, Klass::TEXTS.size, "upstream: \"The current beta-version of the corpus consists of 14 texts\""
    assert(Klass::PINS.values.all? { |sha| sha.match?(/\A[0-9a-f]{64}\z/) })
    assert_equal "https://www.dias.ie/wp-content/uploads/2014/04/cam.psd", Klass.file_url("cam")
  end

  # --- discover -------------------------------------------------------------------

  def test_discover_mints_one_document_per_corpus_file_in_the_manuals_order
    assert_equal %W[#{PREFIX}cam #{PREFIX}mass #{PREFIX}fr], Klass.new.discover(FIXTURES).map(&:id)
  end

  def test_nothing_is_skipped_and_strangers_are_unrecognized
    assert_equal 0, Klass.new.discovery_skips(FIXTURES).skipped_by_rule
    assert_equal 0, Klass.new.discovery_skips(FIXTURES).unrecognized
    with_copy do |dir|
      File.write(File.join(dir, "cam", "notes.txt"), "x")
      File.write(File.join(dir, "cam", Nabu::FileFetch::STATE_FILE), "{}")
      skips = Klass.new.discovery_skips(dir)
      assert_equal 1, skips.unrecognized
      assert_equal ["cam/notes.txt: not a POMIC corpus file — unrecognized, review"], skips.notes
    end
  end

  def test_discover_of_an_unfetched_workdir_yields_nothing
    Dir.mktmpdir { |dir| assert_empty Klass.new.discover(dir).to_a }
  end

  # --- parse ---------------------------------------------------------------------

  def test_passages_are_the_trees_with_a_surface
    assert_equal({ "cam" => 6, "mass" => 3, "fr" => 2 }, %w[cam mass fr].to_h { |stem| [stem, parse(stem).size] })
    assert_equal "#{PREFIX}mass:37~2", parse("mass").passages.last.urn
  end

  def test_a_known_old_irish_snippet_with_its_translation
    passage = parse("cam").find { |p| p.urn == "#{PREFIX}cam:4" }
    assert_includes passage.text, "ara tinōla soalchi"
    assert passage.annotations.fetch("translation").start_with?("This is the word that our lord Jesus says")
    assert_equal "sga", passage.language
  end

  def test_language_follows_the_registry_bands_over_the_manuals_dates
    assert_equal "sga", parse("cam").language
    assert_equal "sga", parse("mass").language
    assert_equal "mga", parse("fr").language, "Fingal Rónáin: early 10th century"
    assert_equal "sga", Klass.language_for([867, 933]), "a date straddling 900 stays on the parent"
    assert_equal "sga", Klass.language_for(nil), "undated: the coarse parent"
    assert_equal "mga", Klass.language_for([1067, 1133])
    assert_equal %w[lat lat lat lat sga sga], parse("cam").map(&:language), "the Latin scripture trees are lat"
  end

  def test_document_metadata_carries_the_manuals_record
    document = parse("cam")
    assert_equal "Cambrai Homily", document.title
    meta = document.metadata
    assert_equal({ "not_before" => 667, "not_after" => 700, "class" => "composition", "raw" => "late 7th century" },
                 meta["date"])
    assert_equal "Cambrai Homily", meta["work"]
    assert_equal "Cambrai, Bibliothèque Municipale, MS. 679 (formerly 619), ff. 37rb-38rb", meta["manuscript"]
    assert_equal "cam.psd", meta["file"]
    assert_includes meta["citation"], "Lash, Elliott. 2014."
  end

  def test_the_undated_text_mints_no_date
    refute Klass::TEXTS.fetch("tdh").key?(:bounds) && Klass::TEXTS.fetch("tdh")[:bounds]
    with_copy do |dir|
      FileUtils.mkdir_p(File.join(dir, "tdh"))
      FileUtils.cp(File.join(dir, "fr", "fr.psd"), File.join(dir, "tdh", "tdh.psd"))
      adapter = Klass.new
      document = adapter.parse(adapter.discover(dir).find { |r| r.id == "#{PREFIX}tdh" })
      refute document.metadata.key?("date")
      assert_equal "sga", document.language
    end
  end

  def test_an_invalid_byte_quarantines_the_file
    with_copy do |dir|
      File.binwrite(File.join(dir, "fr", "fr.psd"), "( (IP-MAT (ID fr.1) (N-N \xFF)))".b)
      adapter = Klass.new
      assert_raises(Nabu::ParseError) { adapter.parse(adapter.discover(dir).find { |r| r.id == "#{PREFIX}fr" }) }
    end
  end

  def test_idempotent_two_parses_are_identical
    view = ->(document) { document.map { |p| [p.urn, p.language, p.text, p.annotations] } }
    assert_equal view.call(parse("mass")), view.call(parse("mass"))
  end

  # --- store: idempotent double-load -----------------------------------------------

  def test_loads_idempotently_into_the_store
    catalog = store_test_db
    source = Nabu::Store::Source.create(slug: "pomic", name: "POMIC", adapter_class: Klass.name,
                                        license_class: "research_private")
    adapter = Klass.new
    first = Nabu::Store::Loader.new(db: catalog, source: source).load_from(adapter, workdir: FIXTURES, full: true)
    assert_equal 3, first.added
    assert_equal 0, first.errored
    assert_equal 11, catalog[:passages].count
    second = Nabu::Store::Loader.new(db: catalog, source: source).load_from(adapter, workdir: FIXTURES, full: true)
    assert_equal 3, second.skipped, "a byte-identical reload skips every document"
    assert_equal 11, catalog[:passages].count
    assert_equal [1], catalog[:passages].distinct.select_map(:revision)
  end

  # --- registry ------------------------------------------------------------------

  def test_registry_row_exists_wired_and_frozen
    entry = Nabu::SourceRegistry.load(File.join(Nabu::Config::PROJECT_ROOT, "config", "sources"))["pomic"]
    refute_nil entry
    assert_equal Klass, entry.adapter_class
    assert_equal "frozen", entry.sync_policy
    assert entry.wired, "wired after the verified first sync of 2026-12-13"
  end

  # --- fetch (WebMock only) ----------------------------------------------------------

  def test_fetch_downloads_each_pinned_file_into_its_own_folder
    bodies = %w[cam fr].to_h { |stem| [stem, File.binread(File.join(FIXTURES, stem, "#{stem}.psd"))] }
    bodies.each { |stem, body| stub_request(:get, Klass.file_url(stem)).to_return(status: 200, body: body) }
    Dir.mktmpdir do |workdir|
      adapter = Klass.new(stems: bodies.keys, pins: bodies.transform_values { |b| Digest::SHA256.hexdigest(b) })
      adapter.fetch(workdir)
      assert File.file?(File.join(workdir, "cam", "cam.psd"))
      assert_equal %W[#{PREFIX}cam #{PREFIX}fr], adapter.discover(workdir).map(&:id)
      assert_equal 0, adapter.discovery_skips(workdir).unrecognized, "fetch state files are not strangers"
    end
  end

  def test_fetch_aborts_on_sha_drift_before_touching_the_tree
    stub_request(:get, Klass.file_url("cam")).to_return(status: 200, body: "( (IP-MAT (ID cam.0)))")
    Dir.mktmpdir do |workdir|
      error = assert_raises(Nabu::FetchError) { Klass.new(stems: ["cam"]).fetch(workdir) }
      assert_match(/drifted/, error.message)
      refute File.exist?(File.join(workdir, "cam", "cam.psd"))
    end
  end

  private

  def parse(stem)
    adapter = Klass.new
    adapter.parse(adapter.discover(FIXTURES).find { |r| r.id == "#{PREFIX}#{stem}" })
  end

  def with_copy
    Dir.mktmpdir do |dir|
      FileUtils.cp_r(File.join(FIXTURES, "."), dir)
      yield dir
    end
  end
end
