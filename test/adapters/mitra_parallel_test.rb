# frozen_string_literal: true

require "test_helper"
require "digest"
require "fileutils"
require "tmpdir"

# MITRA-parallel adapter tests: the Dharmamitra sentence-aligned Buddhist
# corpus (v3) — three gzipped NDJSON direction files fetched at a pinned
# commit, gunzipped beside themselves, one document per work pair and
# side (the root text's side + its `-lzh`/`-xct` translation sibling,
# suffix-equal bead by bead), the reverse-direction duplicates skipped
# by rule. Fixtures are records cut verbatim from the real files
# (test/fixtures/mitra-parallel/README.md).
class MitraParallelTest < Minitest::Test
  include AdapterConformance
  include StoreTestDB

  Adapter = Nabu::Adapters::MitraParallel
  FIXTURES = Nabu::TestSupport.fixtures("mitra-parallel")

  SA_ZH_PAIR = "urn:nabu:mitra-parallel:SA_K12_n2967u:ZH_T18_0885_004:sa-zh"

  def setup
    super
    @workdir = Dir.mktmpdir("mitra-parallel")
    FileUtils.cp_r(Dir.glob(File.join(FIXTURES, "*")), @workdir)
    Adapter.materialize!(@workdir)
  end

  def teardown
    FileUtils.remove_entry(@workdir) if @workdir && Dir.exist?(@workdir)
    super
  end

  def conformance_adapter
    Adapter.new
  end

  def conformance_workdir
    @workdir
  end

  def conformance_expected_source_id
    "mitra-parallel"
  end

  def refs
    conformance_adapter.discover(@workdir).to_a
  end

  def parse_urn(urn)
    ref = refs.find { |r| r.id == urn }
    refute_nil ref, "no ref for #{urn}"
    conformance_adapter.parse(ref)
  end

  # --- manifest ---------------------------------------------------------------

  def test_manifest_quotes_the_licence_and_is_non_commercial
    manifest = Adapter.manifest
    assert_equal "mitra-parallel", manifest.id
    assert_equal "nc", manifest.license_class
    assert_match(/CC BY-NC-SA 4\.0/, manifest.license)
    assert_match(/Commercial use is not permitted/, manifest.license)
    assert_match(/Dharmamitra/, manifest.license)
    assert_equal "https://github.com/dharmamitra/mitra-parallel", manifest.upstream_url
  end

  def test_parse_is_declared_pure_per_ref
    assert Adapter.parallel_parse?
  end

  def test_the_gunzipped_files_are_declared_materializations
    assert_equal [Adapter::NDJSON_DIR], Adapter.materialized_paths
  end

  # --- discovery --------------------------------------------------------------

  def test_one_document_per_work_pair_and_side
    ids = refs.map(&:id)
    # 14 work pairs in the three accepted slices, each a root document and
    # its translation sibling.
    assert_equal 28, ids.size
    assert_includes ids, SA_ZH_PAIR
    assert_includes ids, "#{SA_ZH_PAIR}-lzh"
    assert_includes ids, "urn:nabu:mitra-parallel:SA_K02_sspp2_3u:BO_K02_D0008-4:sa-bo"
    assert_includes ids, "urn:nabu:mitra-parallel:SA_K02_sspp2_3u:BO_K02_D0008-4:sa-bo-xct"
    assert_includes ids, "urn:nabu:mitra-parallel:BO_K05_D0011:ZH_T07_0220c_413:bo-zh-lzh"
    assert_equal ids.sort, ids, "refs come sorted by urn"
  end

  # The sync/rebuild seam builds the adapter from its shipped registry
  # row, not from Adapter.new: the row must construct, and the adapter it
  # builds must hold both sides (the sibling is the parallel text, held
  # unconditionally — no flag gates it).
  def test_the_registry_builds_the_adapter_from_its_shipped_row
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    adapter = registry["mitra-parallel"].build_adapter
    assert_instance_of Adapter, adapter
    assert_equal refs.map(&:id), adapter.discover(@workdir).map(&:id)
  end

  def test_a_pair_split_across_the_file_reads_every_run
    ref = refs.find { |r| r.id == SA_ZH_PAIR }
    assert_equal 2, ref.metadata.fetch("ranges").size, "upstream interleaves another pair between the runs"
    document = conformance_adapter.parse(ref)
    assert_equal 7, document.passages.size
    assert_equal (1..7).map { |n| "#{SA_ZH_PAIR}:#{n}" }, document.passages.map(&:urn)
  end

  def test_reverse_direction_files_are_skipped_by_rule
    skips = conformance_adapter.discovery_skips(@workdir)
    assert_equal 1, skips.skipped_by_rule
    assert_equal 0, skips.unrecognized
    assert_match(/zh-sa_matches\.ndjson\.gz/, skips.notes.join("\n"))
    refute(refs.any? { |r| r.id.end_with?(":zh-sa") }, "the reverse file mints nothing")
  end

  def test_an_unrecognized_line_is_counted_never_dropped_silently
    File.open(File.join(@workdir, Adapter::NDJSON_DIR, "sa-zh.ndjson"), "a") { |io| io.write("{\"id\": \"x\"}\n") }
    skips = conformance_adapter.discovery_skips(@workdir)
    assert_equal 1, skips.unrecognized
    assert_match(/sa-zh\.ndjson line 12/, skips.notes.join("\n"))
  end

  def test_an_unfetched_workdir_discovers_nothing
    Dir.mktmpdir { |dir| assert_empty conformance_adapter.discover(dir).to_a }
  end

  # --- parse: the two sides ----------------------------------------------------

  def test_root_and_sibling_are_suffix_equal_bead_by_bead
    root = parse_urn(SA_ZH_PAIR)
    sibling = parse_urn("#{SA_ZH_PAIR}-lzh")
    assert_equal "san", root.language
    assert_equal "lzh", sibling.language
    assert_equal(root.passages.map { |p| p.urn.delete_prefix(root.urn) },
                 sibling.passages.map { |p| p.urn.delete_prefix(sibling.urn) })
    first = root.passages.first
    assert_equal "san", first.language
    assert_equal %w[SA_K12_n2967u:1211 SA_K12_n2967u:1212 SA_K12_n2967u:1213], first.annotations.fetch("segments")
    assert_in_delta 0.9325, first.annotations.fetch("score"), 1e-9
    assert first.text.start_with?("ityāha ca | atha bhagavān")
    lzh = sibling.passages.first
    assert_equal %w[ZH_T18_0885_004:0488c22_17 ZH_T18_0885_004:0488c24_8], lzh.annotations.fetch("segments")
  end

  def test_multi_segment_beads_join_their_segments
    sibling = parse_urn("urn:nabu:mitra-parallel:SA_K02_sspp2_3u:BO_K02_D0008-4:sa-bo-xct")
    bead = sibling.passages.first
    segments = bead.annotations.fetch("segments")
    assert_equal 9, segments.size, "one Sanskrit sentence against nine Tibetan lines across a volume break"
    assert_equal %w[BO_K02_D0008-4:381a-24 BO_K02_D0008-5:1a-0], segments.first(2)
    assert_equal "xct", bead.language
  end

  def test_titles_and_canon_identifiers_are_mined_from_the_file_ids
    root = parse_urn(SA_ZH_PAIR)
    assert_equal "SA_K12_n2967u ∥ Taishō 885, fasc. 004 — Sanskrit", root.title
    assert_equal "sa-zh", root.metadata.fetch("direction")
    assert_equal "root", root.metadata.fetch("side")
    parallel = root.metadata.fetch("parallel")
    assert_equal "ZH_T18_0885_004", parallel.fetch("file")
    assert_equal({ "volume" => "18", "number" => "0885", "fascicle" => "004", "cbeta" => "T18n0885" },
                 parallel.fetch("taisho"))
    assert_equal "K12", root.metadata.fetch("root").fetch("collection")

    sibling = parse_urn("#{SA_ZH_PAIR}-lzh")
    assert_equal "Taishō 885, fasc. 004 ∥ SA_K12_n2967u — Chinese", sibling.title
    assert_equal "parallel", sibling.metadata.fetch("side")
  end

  def test_tohoku_and_bdrc_identifiers
    derge = parse_urn("urn:nabu:mitra-parallel:BO_K01_D0007A-2:ZH_T01_0026_034:bo-zh")
    assert_equal({ "number" => "7A", "part" => "2" }, derge.metadata.fetch("root").fetch("tohoku"))
    assert_equal "Tōhoku 7A (part 2) ∥ Taishō 26, fasc. 034 — Tibetan", derge.title

    bdrc = parse_urn("urn:nabu:mitra-parallel:SA_T02_bsa006_u:BO_T17_O2MS163914CZ189842:sa-bo-xct")
    assert_equal "O2MS163914CZ189842", bdrc.metadata.fetch("parallel").fetch("bdrc")
    assert_equal "T17", bdrc.metadata.fetch("parallel").fetch("collection")
    assert_equal "BDRC O2MS163914CZ189842 ∥ SA_T02_bsa006_u — Tibetan", bdrc.title

    work = parse_urn("urn:nabu:mitra-parallel:BO_T17_MW1PD95844_2595:ZH_T18_0865_001:bo-zh")
    assert_equal "MW1PD95844_2595", work.metadata.fetch("root").fetch("bdrc")
    assert_equal 2, work.passages.size
  end

  # Each side relates to the held edition of its own text: a Taishō file to
  # the CBETA work, a Tōhoku file to the Derge Kangyur (Toh 1–1108) or
  # Tengyur (Toh 1109–) text — the base number, a MITRA file part being a
  # split of the same text. Sanskrit and BDRC files carry no edge.
  def test_each_side_relates_to_the_held_canon_document_of_its_text
    assert_nil parse_urn(SA_ZH_PAIR).metadata["related"], "a GRETIL-derived Sanskrit file has no held target"
    assert_equal ["urn:nabu:cbeta:T18n0885"], parse_urn("#{SA_ZH_PAIR}-lzh").metadata.fetch("related")

    kangyur = "urn:nabu:mitra-parallel:BO_K01_D0007A-2:ZH_T01_0026_034:bo-zh"
    assert_equal ["urn:nabu:derge-kangyur:toh7a"], parse_urn(kangyur).metadata.fetch("related")
    assert_equal ["urn:nabu:cbeta:T01n0026"], parse_urn("#{kangyur}-lzh").metadata.fetch("related")

    bdrc = "urn:nabu:mitra-parallel:SA_T02_bsa006_u:BO_T17_O2MS163914CZ189842:sa-bo-xct"
    assert_nil parse_urn(bdrc).metadata["related"], "a BDRC file has no held target"
    assert Adapter.reference_edges?, "the related urns ride the links journal"
  end

  def test_a_tengyur_number_relates_to_the_derge_tengyur
    adapter = Adapter.new
    assert_equal "urn:nabu:derge-tengyur:toh4090", adapter.send(:canon_urn, "BO_T06_D4090")
    assert_equal "urn:nabu:derge-tengyur:toh1109", adapter.send(:canon_urn, "BO_T01_D1109")
    assert_equal "urn:nabu:derge-kangyur:toh1108", adapter.send(:canon_urn, "BO_K12_D1108")
    assert_equal "urn:nabu:derge-kangyur:toh1", adapter.send(:canon_urn, "BO_K01_D0001-3")
  end

  def test_unicode_file_ids_stay_verbatim_in_the_urn
    urn = "urn:nabu:mitra-parallel:SA_K12_Āgama_Mañjuśrīnāmasaṃgīti_Davidson_1981:ZH_T20_1187_002:sa-zh"
    document = parse_urn(urn)
    assert_equal urn, document.urn
    assert_equal 1, document.passages.size
  end

  def test_a_record_of_another_pair_inside_the_ranges_is_a_parse_error
    ref = refs.find { |r| r.id == SA_ZH_PAIR }
    whole = [[0, File.size(ref.path)]]
    broken = ref.with(metadata: ref.metadata.merge("ranges" => whole))
    error = assert_raises(Nabu::ParseError) { conformance_adapter.parse(broken) }
    assert_match(/belongs to/, error.message)
  end

  # --- show --parallel: the loaded pair aligns bead for bead ------------------

  def test_the_loaded_siblings_pair_bead_for_bead_through_query_parallel
    catalog = load_fixture_catalog
    result = Nabu::Query::Parallel.new(catalog: catalog).run(SA_ZH_PAIR, lang: "lzh")
    assert_equal "#{SA_ZH_PAIR}-lzh", result.right.urn
    assert_equal [:pair] * 7, result.groups.map(&:kind)

    back = Nabu::Query::Parallel.new(catalog: catalog).run("#{SA_ZH_PAIR}-lzh:3", lang: "san")
    assert_equal SA_ZH_PAIR, back.right.urn
  end

  def test_a_hyphenated_file_id_never_borrows_its_neighbours_sibling
    catalog = load_fixture_catalog
    work = "urn:nabu:mitra-parallel:SA_K02_sspp2_3u:BO_K02_D0008-4:sa-bo"
    result = Nabu::Query::Parallel.new(catalog: catalog).run(work, lang: "xct")
    assert_equal "#{work}-xct", result.right.urn
  end

  # --- fetch --------------------------------------------------------------------

  def test_fetch_streams_the_three_files_verifies_the_pins_and_gunzips
    bodies = stub_directions
    Dir.mktmpdir do |dir|
      report = pinned_adapter(bodies).fetch(dir)
      Adapter::DIRECTIONS.each do |direction|
        gz = File.join(dir, direction, "#{direction}_matches.ndjson.gz")
        assert_equal bodies.fetch(direction), File.binread(gz)
        assert File.file?(File.join(dir, Adapter::NDJSON_DIR, "#{direction}.ndjson"))
      end
      assert_match(/sha256 pins verified/, report.notes)
      assert_equal 28, conformance_adapter.discover(dir).count
    end
  end

  def test_fetch_aborts_on_a_pin_mismatch_with_the_tree_untouched
    bodies = stub_directions
    pins = bodies.transform_values { |body| Digest::SHA256.hexdigest(body) }
    pins["bo-zh"] = "0" * 64
    Dir.mktmpdir do |dir|
      error = assert_raises(Nabu::FetchError) { Adapter.new(pins: pins).fetch(dir) }
      assert_match(/re-pin/, error.message)
      refute File.exist?(File.join(dir, "bo-zh", "bo-zh_matches.ndjson.gz"))
      refute Dir.exist?(File.join(dir, Adapter::NDJSON_DIR))
    end
  end

  def test_the_pins_are_the_v3_files_at_the_pinned_commit
    assert_match(/\A\h{40}\z/, Adapter::COMMIT)
    assert_equal Adapter::DIRECTIONS.sort, Adapter::PINS.keys.sort
    Adapter::PINS.each_value { |pin| assert_match(/\A\h{64}\z/, pin) }
    assert_equal "https://raw.githubusercontent.com/dharmamitra/mitra-parallel/#{Adapter::COMMIT}/v3/sa-zh_matches.ndjson.gz",
                 Adapter.file_url("sa-zh")
  end

  private

  def load_fixture_catalog
    catalog = store_test_db
    source = Nabu::Store::Source.create(slug: "mitra-parallel", name: "MITRA", adapter_class: Adapter.name,
                                        license_class: "nc")
    adapter = conformance_adapter
    documents = refs.map { |ref| adapter.parse(ref) }
    Nabu::Store::Loader.new(db: catalog, source: source).load(documents, full: false)
    catalog
  end

  def stub_directions
    Adapter::DIRECTIONS.to_h do |direction|
      body = File.binread(File.join(FIXTURES, direction, "#{direction}_matches.ndjson.gz"))
      stub_request(:get, Adapter.file_url(direction)).to_return(status: 200, body: body)
      [direction, body]
    end
  end

  def pinned_adapter(bodies)
    Adapter.new(pins: bodies.transform_values { |body| Digest::SHA256.hexdigest(body) })
  end
end
