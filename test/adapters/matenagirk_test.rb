# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "digest"

# Nabu::Adapters::Matenagirk — the Digital Matenagirk Hayots verticals
# (Zenodo 14841249, CC BY 4.0): thirteen fifth-century Classical Armenian
# authors, machine OCR + machine lemma/POS, read through the cgpg-vert
# family's MATENAGIRK dialect. Fixtures: three author verticals trimmed to
# whole edition pages (Koriun 229–230, Grigor 148 with its "(var." row,
# Mambre 1095 and 1111 with their section labels), plus the two rejected
# deliveries (plain text, raw OCR — the "_ocr..txt" spelling included).
class MatenagirkTest < Minitest::Test
  include AdapterConformance
  include StoreTestDB

  FIXTURES = Nabu::TestSupport.fixtures("matenagirk")
  ZIP_URL = "https://zenodo.org/api/records/14841249/files/MatenagirkHayots.zip/content"
  KORIUN = "urn:nabu:matenagirk:koriun"
  MAMBRE = "urn:nabu:matenagirk:mambre"
  GREGOR = "urn:nabu:matenagirk:gregor-lus"

  def conformance_adapter = Nabu::Adapters::Matenagirk.new

  def conformance_workdir = FIXTURES

  def conformance_expected_source_id = "matenagirk"

  def adapter = conformance_adapter

  def test_one_document_per_author_vertical_in_deposit_order
    assert_equal [GREGOR, KORIUN, MAMBRE], adapter.discover(FIXTURES).map(&:id)
  end

  def test_the_plain_text_and_raw_ocr_deliveries_are_counted_skips
    skips = adapter.discovery_skips(FIXTURES)
    assert_equal 3, skips.skipped_by_rule
    assert(skips.notes.any? { |note| note.start_with?("MH_1_1_01_Gregor_Lus_HYE_ocr..txt") },
           "the deposit's double-dot spelling is matched too")
  end

  def test_koriun_is_classical_armenian_paged_by_the_edition
    document = parse(KORIUN)
    assert_equal "xcl", document.language
    assert_equal "Koriun — The Life of Mashtots (Patmutʿiwn varucʿ ew mahuan Mesropay)", document.title
    assert_equal ["#{KORIUN}:p229", "#{KORIUN}:p230"], document.passages.map(&:urn)
    first = document.first
    assert_equal 229, first.annotations["ed_page"]
    assert first.text.start_with?("Բնագիր Ա ՊԱՏՄՈՒԹԻՒՆ ՎԱՐՈՒՑ ԵՒ ՄԱՀՈՒԱՆ"), first.text[0, 60]
    assert_includes first.text, "Զազքանազեան ազգին"
    refute_includes first.text, "\n", "a page without section labels is one line"
    assert_nil first.annotations["sections"]
  end

  def test_tokens_take_the_bare_lemma_and_keep_the_segmented_analysis
    tokens = parse(KORIUN).first.annotations["tokens"]
    assert_equal 204, tokens.size
    assert_equal({ "form" => "ՊԱՏՄՈՒԹԻՒՆ", "lemma" => "պատմութիւն", "pos" => "N+Com" }, tokens[2])
    holy = tokens.find { |token| token["form"] == "ՍՐԲՈՅՆ" }
    assert_equal({ "form" => "ՍՐԲՈՅՆ", "lemma" => "սուրբ", "analysis" => "սուրբ@ն", "pos" => "A@PRO+Dem" }, holy)
  end

  def test_a_bare_apparatus_row_rides_as_a_form_only_token
    page = parse(GREGOR).first
    assert_equal "#{GREGOR}:p148", page.urn
    assert_includes page.annotations["tokens"], { "form" => "(var." }
    assert_includes page.text, "(var. ասէ)."
    assert_equal 0, parse(GREGOR).metadata["lost_tokens"]
  end

  # Mambre's verticals carry "text T, chap. C, par. P" labels: the page
  # stays the passage, the labels ride it in page order and split its
  # text into lines; upstream's misnumbered paragraph (27 for 97, between
  # 96 and 98) is kept verbatim.
  def test_section_labels_ride_the_page_verbatim
    first, last = parse(MAMBRE).passages
    assert_equal ["#{MAMBRE}:p1095", "#{MAMBRE}:p1111"], [first.urn, last.urn]
    assert_equal ["text 1, Tit.", "text 1, chap. 1, par. Tit.", "text 1, chap. 1, par. 1"],
                 first.annotations["sections"].first(3)
    assert_equal "ՄԱՄԲՐԷԻ ՎԵՐԾԱՆՈՂԻ ՃԱՌՔ", first.text.split("\n").first
    sections = last.annotations["sections"]
    assert_equal ["text 1, chap. 2, par. 96", "text 1, chap. 2, par. 27", "text 1, chap. 2, par. 98"],
                 sections[11, 3]
    assert_equal sections.size, last.text.split("\n").size
    assert_equal "text 1, chap. 2, par. 85", last.annotations["tokens"].first["section"]
  end

  def test_metadata_dates_the_author_by_the_deposits_century_label
    meta = parse(KORIUN).metadata
    assert_equal({ "not_before" => 401, "not_after" => 500, "raw" => "5th Cent.", "class" => "composition" },
                 meta["date"])
    assert_equal "MH 5th Cent. Arm. Auth. - Koriun", meta["doc_id"]
    assert_equal "Koriun", meta["author"]
    assert_equal 1, meta["mh_volume"]
    assert_equal "machine-ocr", meta["text_nature"]
    assert_equal "vita", meta.dig("facets", "genre", "value")
    assert_equal "homilies", parse(MAMBRE).metadata.dig("facets", "genre", "value")
  end

  def test_every_shipped_genre_label_folds_onto_a_house_class
    shipped = Nabu::Kinds.load(classes_path: File.expand_path("../../config/kind_classes.yml", __dir__),
                               map_path: File.expand_path("../../config/kind_map.yml", __dir__))
    assert_equal "genre", shipped.facet_for("matenagirk")
    Nabu::Adapters::Matenagirk::WORKS.each_value do |entry|
      next unless entry[:genre]

      refute_includes shipped.normalize("matenagirk", entry[:genre]), "unmapped", entry[:genre]
    end
  end

  def test_loads_idempotently_and_feeds_the_lemma_index
    db = store_test_db
    source = Nabu::Store::Source.create(slug: "matenagirk", name: "Digital Matenagirk Hayots",
                                        adapter_class: "Nabu::Adapters::Matenagirk",
                                        license_class: "attribution")
    first = Nabu::Store::Loader.new(db: db, source: source).load_from(adapter, workdir: FIXTURES)
    assert_equal [3, 0], [first.added, first.errored]
    assert_equal 5, db[:passages].count
    second = Nabu::Store::Loader.new(db: db, source: source).load_from(adapter, workdir: FIXTURES)
    assert_equal [0, 3], [second.errored, second.skipped]
    assert_equal [1], db[:passages].distinct.select_map(:revision)
  ensure
    db&.disconnect
  end

  def test_fetch_verifies_the_pin_and_unpacks_the_stripped_tree
    body = stub_zip_body
    stub_request(:get, ZIP_URL).to_return(status: 200, body: body)
    Dir.mktmpdir do |workdir|
      instance = Nabu::Adapters::Matenagirk.new(pin: Digest::SHA256.hexdigest(body))
      assert_equal Digest::SHA256.hexdigest(body), instance.fetch(workdir).sha
      assert_equal [GREGOR, KORIUN, MAMBRE], instance.discover(workdir).map(&:id),
                   "the single top directory is stripped"
    end
  end

  def test_fetch_aborts_on_a_pin_miss_with_the_tree_untouched
    stub_request(:get, ZIP_URL).to_return(status: 200, body: stub_zip_body)
    Dir.mktmpdir do |workdir|
      error = assert_raises(Nabu::FetchError) { Nabu::Adapters::Matenagirk.new.fetch(workdir) }
      assert_match(/sha256 pin/, error.message)
      assert_empty Dir.children(workdir)
    end
  end

  def test_registry_entry_agrees_with_the_manifest
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["matenagirk"]
    refute_nil entry
    assert_equal "Nabu::Adapters::Matenagirk", entry.adapter_class_name
    assert_equal "attribution", entry.manifest.license_class
    assert_equal "manual", entry.sync_policy
  end

  private

  def parse(urn)
    ref = adapter.discover(FIXTURES).find { |candidate| candidate.id == urn } || flunk("no ref #{urn}")
    adapter.parse(ref)
  end

  # A zip shaped like the deposit: one top directory holding the files.
  def stub_zip_body
    Dir.mktmpdir do |dir|
      top = File.join(dir, "mh_zenodo_20250208")
      FileUtils.mkdir_p(top)
      Dir.glob(File.join(FIXTURES, "MH_*")).each { |path| FileUtils.cp(path, top) }
      zip_path = File.join(dir, "mh.zip")
      Nabu::Shell.run("zip", "-q", "-r", zip_path, "mh_zenodo_20250208", chdir: dir)
      return File.binread(zip_path)
    end
  end
end
