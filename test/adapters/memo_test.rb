# frozen_string_literal: true

require "test_helper"
require "support/adapter_conformance"
require "digest"
require "fileutils"
require "json"
require "tmpdir"

# MeMo corpus v1.1 (MiMe-MeMo/Corpus-v1.1 on Hugging Face): Danish and
# Norwegian novels 1870–1899, one document per VOLUME file in texts/, one
# passage per page. The fixture (test/fixtures/memo/README.md names every
# grain) is what the adapter's own fetch materializes, trimmed: four real
# volume files — Cathinka Nielsen's Rejsen (a woman, Danish), Jonas Lie's
# Naar Sol gaar ned (Norwegian; a v1.1 reprocessed file whose every page
# opens with U+FEFF), both volumes of Drachmann's Forskrevet (one novel, two
# files) — the real metadata CSV cut to their rows plus a catalogue row with
# no file and one whose file the release does not carry, the pinned listing,
# and one specimen of each rejected grain: a normalized/ twin and the head
# of memo_all.vrt. No network: fetch runs against WebMock stubs of the real
# Hugging Face URLs.
class MemoTest < Minitest::Test
  include AdapterConformance

  FIXTURES = Nabu::TestSupport.fixtures("memo")
  ADAPTER = Nabu::Adapters::Memo
  BOM = 0xFEFF.chr(Encoding::UTF_8)
  URN = "urn:nabu:memo:"
  REJSEN = "#{URN}1887_NielsenC_Rejsen".freeze
  LIE = "#{URN}1895_LieJ_NaarSolGaarNed".freeze
  FORSKREVET1 = "#{URN}1890_Drachmann_Forskrevet_1".freeze
  FORSKREVET2 = "#{URN}1890_Drachmann_Forskrevet_2".freeze
  TEXT_FILES = %w[1887_NielsenC_Rejsen 1890_Drachmann_Forskrevet_1 1890_Drachmann_Forskrevet_2
                  1895_LieJ_NaarSolGaarNed].freeze

  def conformance_adapter = ADAPTER.new(delay: 0)
  def conformance_workdir = FIXTURES
  def conformance_expected_source_id = "memo"

  def documents
    @documents ||= ADAPTER.new(delay: 0).then { |a| a.discover(FIXTURES).to_h { |ref| [ref.id, a.parse(ref)] } }
  end

  def page(urn, number)
    documents.fetch(urn).find { |p| p.urn == "#{urn}:#{number}" } || flunk("no page #{number} in #{urn}")
  end

  def blob_sha(bytes) = Digest::SHA1.hexdigest("blob #{bytes.bytesize}\0#{bytes}")

  # --- manifest -------------------------------------------------------------------

  def test_manifest_states_the_cards_licence_and_credits_the_compilers
    manifest = ADAPTER.manifest
    assert_equal "memo", manifest.id
    assert_equal "open", manifest.license_class
    assert_match(/cc-by-4\.0/, manifest.license)
    assert_match(/Bjerring-Hansen/, manifest.credit)
    assert_match(/Royal Danish Library/, manifest.credit)
    assert_equal "https://huggingface.co/datasets/MiMe-MeMo/Corpus-v1.1", manifest.upstream_url
    assert_equal "7205897f1f3ee65e296072f3e96d49488e54e8ce", ADAPTER::REVISION
  end

  def test_every_fetch_made_path_is_declared
    assert_equal ["hf-tree.json", "dataset-card.md", "MeMo-corpus-metadata-v1.1-2023-06-20.csv",
                  "MeMo-corpus-metadata-v1.1-2023-06-20.schema.csv", "texts"], ADAPTER.materialized_paths
  end

  # --- discover: the grains -----------------------------------------------------------

  def test_discover_yields_one_document_per_volume_file_in_listing_order
    assert_equal [REJSEN, FORSKREVET1, FORSKREVET2, LIE], ADAPTER.new.discover(FIXTURES).map(&:id)
  end

  def test_the_normalized_twins_and_the_vrt_skip_by_rule
    skips = ADAPTER.new.discovery_skips(FIXTURES)
    assert_equal 5, skips.skipped_by_rule
    assert skips.clean?
    assert_equal [
      "4 file(s) in normalized/: skipped by rule — the orthographically normalized twin of a texts/ " \
      "volume (modern spelling, nouns lower-cased, aa → å): an editorial derivative, not the printed text",
      "1 file(s) memo_all.vrt: skipped by rule — the corpus as one CWB vertical file (tokenized and " \
      "annotated copies of the same texts/ volumes, never fetched)"
    ], skips.notes
  end

  def test_a_texts_file_without_a_catalogue_row_or_a_listing_entry_is_unrecognized
    Dir.mktmpdir do |dir|
      FileUtils.cp_r(Dir.glob(File.join(FIXTURES, "*")), dir)
      FileUtils.cp(File.join(dir, "texts", "1887_NielsenC_Rejsen.txt"), File.join(dir, "texts", "1899_X_Y.txt"))
      FileUtils.rm(File.join(dir, "texts", "1890_Drachmann_Forskrevet_2.txt"))
      adapter = ADAPTER.new
      assert_equal [REJSEN, FORSKREVET1, LIE], adapter.discover(dir).map(&:id)
      skips = adapter.discovery_skips(dir)
      assert_equal 2, skips.unrecognized
      assert_includes skips.notes, "texts/1890_Drachmann_Forskrevet_2.txt: listed at the pinned revision " \
                                   "but not on disk (an interrupted fetch)"
      assert_includes skips.notes, "texts/1899_X_Y.txt: not in the pinned listing"
    end
  end

  def test_a_listed_volume_without_a_catalogue_row_is_unrecognized_never_guessed
    Dir.mktmpdir do |dir|
      FileUtils.cp_r(Dir.glob(File.join(FIXTURES, "*")), dir)
      csv = File.join(dir, ADAPTER::METADATA_FILE)
      File.write(csv, File.readlines(csv).reject { |line| line.include?("1887_NielsenC_Rejsen") }.join)
      adapter = ADAPTER.new
      refute_includes adapter.discover(dir).map(&:id), REJSEN
      assert_includes adapter.discovery_skips(dir).notes,
                      "texts/1887_NielsenC_Rejsen.txt: no row in #{ADAPTER::METADATA_FILE} names it"
    end
  end

  def test_a_workdir_without_the_listing_yields_nothing_and_says_so
    Dir.mktmpdir do |dir|
      FileUtils.cp_r(File.join(FIXTURES, "texts"), dir)
      adapter = ADAPTER.new
      assert_empty adapter.discover(dir).to_a
      assert_equal ["hf-tree.json absent — fetch materializes the pinned listing"],
                   adapter.discovery_skips(dir).notes
    end
  end

  # --- parse: pages ---------------------------------------------------------------------

  def test_a_page_is_a_passage_lines_kept_trailing_spaces_dropped
    rejsen = documents.fetch(REJSEN)
    assert_equal ["#{REJSEN}:1", "#{REJSEN}:2"], rejsen.map(&:urn)
    first = page(REJSEN, 1).text
    assert first.start_with?("Rejsen .\nTestamentet .\nDer var engang en rig og meget fornem frue .\n")
    assert first.end_with?("saa megen Kraft , at . hun kunde ringe med sin")
    assert page(REJSEN, 2).text.end_with?("Clara forsigtig videre og videre frem paa Vejen .")
  end

  def test_runs_of_blank_lines_are_one_page_break
    forskrevet = documents.fetch(FORSKREVET1)
    assert_equal 5, forskrevet.size
    assert page(FORSKREVET1, 2).text.end_with?("Godt ! Saa gaar vi ! —")
    assert page(FORSKREVET1, 3).text.start_with?("Idet de gik ned igennem Salen")
    assert_equal "ANDEN BOG", page(FORSKREVET1, 4).text
    assert page(FORSKREVET1, 5).text.start_with?("I .\nT\n-L orsdagaften hver Uge")
  end

  # The fixture's BOM-only lines were written empty (README trim facts), so
  # its leading run is one break before an empty page 1 and the half-title
  # is page 2 (upstream: four BOM-only pages, the half-title page 5).
  def test_the_byte_order_marks_opening_every_page_are_dropped
    lie = documents.fetch(LIE)
    assert_equal([2, 3, 4, 5, 6], lie.map { |p| Integer(p.urn.split(":").last, 10) })
    assert_equal "NAAR SOL GAAR NED", page(LIE, 2).text
    assert page(LIE, 3).text.start_with?("JONAS LIE\nNAAR SOL GAAR NED\nFORTÆLLING\nKJØBENHAVN\n")
    assert page(LIE, 5).text.start_with?("I.\nDet var ikke saa grejt for Terna, hun\n")
    refute(lie.any? { |p| p.text.include?(BOM) })
  end

  def with_volume_text(text)
    Dir.mktmpdir do |dir|
      FileUtils.cp_r(Dir.glob(File.join(FIXTURES, "*")), dir)
      File.write(File.join(dir, "texts", "1890_Drachmann_Forskrevet_2.txt"), text)
      adapter = ADAPTER.new
      yield adapter, adapter.discover(dir).find { |ref| ref.id == FORSKREVET2 }
    end
  end

  def test_a_page_holding_only_a_byte_order_mark_keeps_its_number_and_mints_nothing
    text = "#{BOM} \n\n#{BOM} \n\n#{BOM}I . \nAT Menneskene \n\n#{BOM} \n\n#{BOM}slut . \n\n"
    with_volume_text(text) do |adapter, ref|
      assert_equal([["#{FORSKREVET2}:3", "I .\nAT Menneskene"], ["#{FORSKREVET2}:5", "slut ."]],
                   adapter.parse(ref).map { |p| [p.urn, p.text] })
    end
  end

  # 1877_Bjoernson_Magnhild opens with six newlines: the VRT numbers that
  # empty opening page 1 and the half-title page 2.
  def test_a_file_opening_with_blank_lines_has_an_empty_page_one
    with_volume_text("\n\n\n\n\n\nMagnhild . \n\n\n\nMagnhild \nEn Fortælling \n\n") do |adapter, ref|
      assert_equal(["#{FORSKREVET2}:2", "#{FORSKREVET2}:3"], adapter.parse(ref).map(&:urn))
    end
  end

  def test_a_volume_with_no_text_is_a_parse_error
    Dir.mktmpdir do |dir|
      FileUtils.cp_r(Dir.glob(File.join(FIXTURES, "*")), dir)
      File.write(File.join(dir, "texts", "1890_Drachmann_Forskrevet_2.txt"), "#{BOM} \n\n \n")
      adapter = ADAPTER.new
      ref = adapter.discover(dir).find { |r| r.id == FORSKREVET2 }
      assert_raises(Nabu::ParseError) { adapter.parse(ref) }
    end
  end

  def test_every_passage_is_danish
    assert(documents.values.flat_map(&:to_a).all? { |p| p.language == "da" })
  end

  # --- parse: the catalogue row ---------------------------------------------------------

  def test_a_volume_carries_its_catalogue_row
    doc = documents.fetch(FORSKREVET1)
    assert_equal "da", doc.language
    assert_equal "Forskrevet, vol. 1", doc.title
    meta = doc.metadata
    assert_equal "Holger Drachmann", meta["author"]
    assert_equal "m", meta["author_gender"]
    assert_equal "dk", meta["author_nationality"]
    assert_equal "Forskrevet", meta["title"]
    assert_equal "Roman", meta["subtitle"]
    assert_equal 1, meta["volume"]
    assert_equal "Drachmann_Forskrevet", meta["novel"]
    assert_equal [FORSKREVET1, FORSKREVET2], meta["novel_volumes"]
    assert_equal 1890, meta["year"]
    assert_equal 548, meta["pages"]
    assert_equal "roman", meta["typeface"]
    assert_equal "Gyldendal", meta["publisher"]
    assert_equal "10", meta["price"]
    assert_equal "n", meta["historical"]
    assert_equal "130022888146_vol1", meta["file_id"]
    assert_equal [12, 557], [meta["novel_start"], meta["novel_end"]]
    assert_equal "corrected-ocr", meta["text_nature"]
    assert_equal "https://huggingface.co/datasets/MiMe-MeMo/Corpus-v1.1/resolve/" \
                 "7205897f1f3ee65e296072f3e96d49488e54e8ce/texts/1890_Drachmann_Forskrevet_1.txt", meta["source_url"]
    refute meta.key?("notes"), "an empty cell mints no key"
  end

  def test_the_publication_year_is_the_date
    assert_equal({ "not_before" => 1887, "not_after" => 1887, "raw" => "1887" },
                 documents.fetch(REJSEN).metadata["date"])
  end

  def test_a_single_volume_novel_carries_no_volume_and_cells_are_stripped
    meta = documents.fetch(REJSEN).metadata
    refute meta.key?("volume")
    refute meta.key?("novel_volumes")
    assert_equal "Forfatteren", meta["publisher"]
    assert_equal "Kun på 16 sider? For kort?", meta["notes"]
    assert_equal "Rejsen", documents.fetch(REJSEN).title
  end

  def test_the_facets_carry_author_gender_nationality_and_typeface
    assert_equal({ "author" => { "values" => ["Cathinka Nielsen"] },
                   "author_gender" => { "value" => "female", "raw" => "f" },
                   "author_nationality" => { "value" => "Danish", "raw" => "dk" },
                   "typeface" => { "value" => "roman" } }, documents.fetch(REJSEN).metadata["facets"])
    assert_equal({ "value" => "Norwegian", "raw" => "no" },
                 documents.fetch(LIE).metadata.dig("facets", "author_nationality"))
  end

  def test_an_anonymous_novel_keeps_the_pseudonym_as_its_only_name
    assert_equal "A.T.", ADAPTER.author("firstname" => nil, "surname" => nil, "pseudonym" => "A.T.")
    assert_nil ADAPTER.author("firstname" => nil, "surname" => nil, "pseudonym" => "anonym")
    assert_equal "Henriette Brandis", ADAPTER.author("firstname" => "Henriette", "surname" => "Brandis",
                                                     "pseudonym" => "anonym")
  end

  # --- fetch ----------------------------------------------------------------------------

  def listing(dir_path, names)
    names.map do |name|
      bytes = File.binread(File.join(FIXTURES, dir_path, name))
      { "type" => "file", "oid" => blob_sha(bytes), "size" => bytes.bytesize, "path" => "#{dir_path}/#{name}" }
    end
  end

  def root_listing
    %w[MeMo-corpus-metadata-v1.1-2023-06-20.csv dataset-card.md].map do |name|
      bytes = File.binread(File.join(FIXTURES, name))
      path = name == "dataset-card.md" ? "README.md" : name
      { "type" => "file", "oid" => blob_sha(bytes), "size" => bytes.bytesize, "path" => path }
    end + [
      { "type" => "file", "oid" => blob_sha(SCHEMA), "size" => SCHEMA.bytesize,
        "path" => "MeMo-corpus-metadata-v1.1-2023-06-20.schema.csv" },
      { "type" => "file", "oid" => "a70066790c22f8610a6af4d184d3d866d8f0703f", "size" => 135,
        "lfs" => { "oid" => VRT_SHA256, "size" => 2_499_648_885 }, "path" => "memo_all.vrt" },
      { "type" => "directory", "oid" => "0", "size" => 0, "path" => "normalized" },
      { "type" => "directory", "oid" => "0", "size" => 0, "path" => "texts" }
    ]
  end

  VRT_SHA256 = "d7e98cb550693516716e760ccd84e147bf0e1e8e29ee4cb5f8d22d7f10b20aae"
  SCHEMA = "file_id,\"Filens id-nummer, som er filnavnet når filen kommer fra KB.\"\n"

  def stub_upstream(api_sha: ADAPTER::REVISION)
    stub_request(:get, ADAPTER::API_URL).to_return(status: 200, body: JSON.generate("sha" => api_sha))
    stub_request(:get, ADAPTER::TREE_URL).to_return(status: 200, body: JSON.generate(root_listing))
    stub_request(:get, "#{ADAPTER::TREE_URL}/texts")
      .to_return(status: 200, body: JSON.generate(listing("texts", TEXT_FILES.map { |stem| "#{stem}.txt" })))
    stub_request(:get, "#{ADAPTER::TREE_URL}/normalized")
      .to_return(status: 200, body: JSON.generate(listing("normalized", ["1887_NielsenC_Rejsen.txt"])))
    stub_request(:get, format(ADAPTER::RESOLVE_URL, "README.md"))
      .to_return(status: 200, body: File.binread(File.join(FIXTURES, "dataset-card.md")))
    stub_request(:get, format(ADAPTER::RESOLVE_URL, ADAPTER::METADATA_FILE))
      .to_return(status: 200, body: File.binread(File.join(FIXTURES, ADAPTER::METADATA_FILE)))
    stub_request(:get, format(ADAPTER::RESOLVE_URL, ADAPTER::SCHEMA_FILE)).to_return(status: 200, body: SCHEMA)
    TEXT_FILES.each do |stem|
      stub_request(:get, format(ADAPTER::RESOLVE_URL, "texts/#{stem}.txt"))
        .to_return(status: 200, body: File.binread(File.join(FIXTURES, "texts", "#{stem}.txt")))
    end
  end

  def test_fetch_lands_the_pinned_volumes_the_catalogue_and_the_listing
    stub_upstream
    Dir.mktmpdir do |dir|
      report = ADAPTER.new(delay: 0).fetch(dir)
      assert_equal ADAPTER::REVISION, report.sha
      TEXT_FILES.each do |stem|
        rel = "texts/#{stem}.txt"
        assert_equal File.binread(File.join(FIXTURES, rel)), File.binread(File.join(dir, rel)), rel
      end
      assert_equal File.binread(File.join(FIXTURES, "dataset-card.md")), File.binread(File.join(dir, "dataset-card.md"))
      tree = JSON.parse(File.read(File.join(dir, "hf-tree.json")))
      assert_equal ADAPTER::REVISION, tree["revision"]
      assert_includes tree["files"].map { |e| e["path"] }, "normalized/1887_NielsenC_Rejsen.txt"
      assert_equal "d7e98cb550693516716e760ccd84e147bf0e1e8e29ee4cb5f8d22d7f10b20aae",
                   tree["files"].find { |e| e["path"] == "memo_all.vrt" }["lfs_sha256"]
      refute File.exist?(File.join(dir, "normalized")), "the rejected grains are never fetched"
      assert_equal [REJSEN, FORSKREVET1, FORSKREVET2, LIE], ADAPTER.new.discover(dir).map(&:id)
    end
  end

  def test_a_refetch_skips_every_volume_whose_blob_sha_already_matches
    stub_upstream
    Dir.mktmpdir do |dir|
      ADAPTER.new(delay: 0).fetch(dir)
      ADAPTER.new(delay: 0).fetch(dir)
      TEXT_FILES.each do |stem|
        assert_requested(:get, format(ADAPTER::RESOLVE_URL, "texts/#{stem}.txt"), times: 1)
      end
    end
  end

  def test_a_body_missing_its_blob_sha_pin_raises_and_lands_nothing
    stub_upstream
    stub_request(:get, format(ADAPTER::RESOLVE_URL, "texts/1887_NielsenC_Rejsen.txt"))
      .to_return(status: 200, body: "not the volume")
    Dir.mktmpdir do |dir|
      error = assert_raises(Nabu::FetchError) { ADAPTER.new(delay: 0).fetch(dir) }
      assert_match(/1887_NielsenC_Rejsen\.txt misses its git blob sha/, error.message)
      refute File.exist?(File.join(dir, "texts", "1887_NielsenC_Rejsen.txt"))
      refute File.exist?(File.join(dir, "hf-tree.json")), "the listing lands last"
    end
  end

  def test_upstream_moving_past_the_pin_is_noted_and_the_pin_kept
    stub_upstream(api_sha: "f" * 40)
    Dir.mktmpdir do |dir|
      report = ADAPTER.new(delay: 0).fetch(dir)
      assert_equal ADAPTER::REVISION, report.sha
      assert_match(/upstream main is now f{40}; this source stays pinned to #{ADAPTER::REVISION}/, report.notes)
    end
  end

  def test_the_remote_probe_is_a_liveness_check_on_the_dataset_api
    assert_equal :http_zip, ADAPTER.remote_probe_strategy
    assert_equal [ADAPTER::API_URL], ADAPTER.http_probe_targets.map(&:zip_url)
  end
end
