# frozen_string_literal: true

require "test_helper"
require "support/adapter_conformance"
require "digest"
require "fileutils"
require "json"
require "tmpdir"

# Comma adapter tests: CoMMA (comma-project/comma-jsonl), HTR of medieval
# manuscripts. The fixture workdir (README in the fixture dir) is what the
# adapter's OWN fetch materializes in the sample scope from fetch/: four
# real upstream lines (untrimmed — the smallest of the census) cut out of
# parts_0000.jsonl at the pinned revision and concatenated into a trimmed
# part, the fixture selection pointing into it. No network: fetch runs
# against WebMock stubs of the real HF URLs (ranged GETs answered from the
# trimmed part; the tree listing's pin swapped for the trimmed part's).
class CommaTest < Minitest::Test
  include AdapterConformance

  FIXTURES = Nabu::TestSupport.fixtures("comma")
  FETCH = File.join(FIXTURES, "fetch")
  SELECTION = File.join(FETCH, "selection.yml")
  ADAPTER = Nabu::Adapters::Comma
  CHANTILLY = "urn:nabu:comma:Q206689"
  DOUAI = "urn:nabu:comma:Q239912"
  ANGERS = "urn:nabu:comma:Q209840"
  CAMBRAI = "urn:nabu:comma:Q240708"
  PART_URL = %r{\Ahttps://huggingface\.co/datasets/comma-project/comma-jsonl/resolve/#{ADAPTER::REVISION}/(parts_\d{4}\.jsonl)\z}

  def conformance_adapter = ADAPTER.new(selection: SELECTION)
  def conformance_workdir = FIXTURES
  def conformance_expected_source_id = "comma"

  def adapter(selection: SELECTION) = ADAPTER.new(selection: selection, delay: 0)

  def documents
    @documents ||= adapter.then { |a| a.discover(FIXTURES).to_h { |ref| [ref.id, a.parse(ref)] } }
  end

  def part_bytes = File.binread(File.join(FETCH, "parts_0000.jsonl"))

  # The part answers a ranged GET with 206 and the slice, a plain GET
  # with the whole file (the all scope).
  def stub_upstream(api_sha: ADAPTER::REVISION, parts: { "parts_0000.jsonl" => part_bytes })
    api = JSON.parse(File.read(File.join(FETCH, "api-dataset.json"))).merge("sha" => api_sha)
    stub_request(:get, ADAPTER::API_URL).to_return(status: 200, body: JSON.generate(api))
    stub_request(:get, ADAPTER::TREE_URL).to_return(status: 200, body: File.read(File.join(FETCH, "tree.json")))
    stub_request(:get, format(ADAPTER::RESOLVE_URL, "README.md"))
      .to_return(status: 200, body: File.binread(File.join(FETCH, "README.md")))
    stub_request(:get, PART_URL).to_return do |request|
      body = parts.fetch(request.uri.path[/parts_\d{4}\.jsonl/])
      range = request.headers["Range"].to_s.match(/\Abytes=(\d+)-(\d+)\z/)
      if range
        { status: 206, body: body.byteslice(Integer(range[1], 10)..Integer(range[2], 10)) }
      else
        { status: 200, body: body }
      end
    end
  end

  def all_scope_selection(dir)
    path = File.join(dir, "all.yml")
    File.write(path, "scope: all\n")
    path
  end

  def materialized_files(dir)
    Dir.glob("**/*", base: dir).reject do |rel|
      File.directory?(File.join(dir, rel)) || rel.start_with?("fetch/", "README.md", "manifest.yml")
    end.sort
  end

  # --- manifest -----------------------------------------------------------------

  def test_manifest_is_attribution_with_the_cards_own_words
    manifest = ADAPTER.manifest
    assert_equal "comma", manifest.id
    assert_equal "attribution", manifest.license_class
    assert_match(/License: CC-BY 4\.0/, manifest.license)
    assert_match(/Biblissima/, manifest.credit)
    assert_match(/Clérice/, manifest.credit)
    assert_equal "comma-jsonl", manifest.parser_family
  end

  def test_the_pin_and_the_materialized_tree_are_declared
    assert_equal "dfaacb6e79900e09f14a9fcd1fb13a1d595c2e0a", ADAPTER::REVISION
    assert_equal %w[dataset-card.md selection.json sample parts], ADAPTER.materialized_paths
    assert_equal 20, ADAPTER::LINES_PER_PASSAGE
  end

  # --- the tracked selection ----------------------------------------------------

  def test_the_tracked_selection_is_the_declared_200_manuscript_sample
    selection = ADAPTER::Selection.load(ADAPTER::SELECTION_PATH)
    assert_equal "sample", selection.scope
    rows = selection.rows
    assert_equal 200, rows.size
    assert_equal 200, rows.map(&:id).uniq.size
    assert_equal({ "lat" => 130, "fre" => 70 }, rows.map(&:language).tally)
    assert_equal 91_207_025, rows.sum(&:bytes)
    assert(rows.all? { |row| row.part.match?(/\Aparts_000[0-6]\.jsonl\z/) && row.id.match?(/\AQ\d+\z/) })
  end

  def test_a_selection_naming_an_unknown_scope_is_refused
    Dir.mktmpdir do |dir|
      path = File.join(dir, "bad.yml")
      File.write(path, "scope: most\n")
      error = assert_raises(Nabu::ValidationError) { ADAPTER::Selection.load(path) }
      assert_match(/scope must be sample or all/, error.message)
    end
  end

  # --- fetch: the sample scope --------------------------------------------------

  def test_sample_fetch_materializes_exactly_the_fixture_tree
    stub_upstream
    Dir.mktmpdir do |dir|
      report = adapter.fetch(dir)
      assert_equal materialized_files(FIXTURES), materialized_files(dir)
      materialized_files(FIXTURES).each do |rel|
        assert_equal File.binread(File.join(FIXTURES, rel)), File.binread(File.join(dir, rel)), rel
      end
      assert_match(/sample: 4 selected, 4 fetched \(34,194 bytes\), 0 already held/, report.notes)
      refute_match(/upstream main is now/, report.notes)
      assert_requested :get, PART_URL, times: 4
    end
  end

  def test_a_held_manuscript_is_never_fetched_again
    stub_upstream
    Dir.mktmpdir do |dir|
      adapter.fetch(dir)
      notes = adapter.fetch(dir).notes
      assert_requested :get, PART_URL, times: 4
      assert_match(/4 selected, 0 fetched \(0 bytes\), 4 already held/, notes)
    end
  end

  def test_upstream_moving_past_the_pin_is_noted_not_followed
    stub_upstream(api_sha: "0" * 40)
    Dir.mktmpdir do |dir|
      notes = adapter.fetch(dir).notes
      assert_match(/upstream main is now 0{40}; the source stays pinned to #{ADAPTER::REVISION}/, notes)
    end
  end

  def test_a_range_landing_on_another_manuscript_raises_and_keeps_nothing
    shifted = part_bytes.byteslice(13_161..) + part_bytes.byteslice(0, 13_161)
    stub_upstream(parts: { "parts_0000.jsonl" => shifted })
    Dir.mktmpdir do |dir|
      error = assert_raises(Nabu::FetchError) { adapter.fetch(dir) }
      assert_match(/parts_0000\.jsonl@0\+13161 is not the line of Q206689/, error.message)
      assert_empty Dir.glob(File.join(dir, "sample", "*"))
    end
  end

  def test_a_server_ignoring_the_range_is_refused
    stub_upstream
    stub_request(:get, PART_URL).to_return(status: 200, body: part_bytes)
    Dir.mktmpdir do |dir|
      error = assert_raises(Nabu::FetchError) { adapter.fetch(dir) }
      assert_match(/HTTP 200/, error.message)
      assert_empty Dir.glob(File.join(dir, "sample", "*"))
    end
  end

  # --- fetch: the all scope -----------------------------------------------------

  def test_all_scope_fetches_the_parts_whole_and_indexes_them
    stub_upstream
    Dir.mktmpdir do |dir|
      wide = adapter(selection: all_scope_selection(dir))
      work = File.join(dir, "work")
      notes = wide.fetch(work).notes
      assert_match(/all: 1 part\(s\) listed, 1 fetched, 0 already held/, notes)
      assert_equal part_bytes, File.binread(File.join(work, "parts", "parts_0000.jsonl"))
      index = File.readlines(File.join(work, "parts", "parts_0000.index.tsv"), chomp: true)
      assert_equal %W[0\t13161\tQ206689\t2051 13161\t11404\tQ239912\t1838
                      24565\t6873\tQ209840\t708 31438\t2756\tQ240708\t309], index
      stamp = JSON.parse(File.read(File.join(work, "parts", "parts_0000.json")))
      assert_equal [ADAPTER::REVISION, 4], stamp.values_at("revision", "rows")
      refs = wide.discover(work).to_a
      assert_equal [CHANTILLY, DOUAI, ANGERS, CAMBRAI], refs.map(&:id)
      wide_doc = wide.parse(refs.last)
      assert_equal documents.fetch(CAMBRAI).map(&:text), wide_doc.map(&:text)
      assert_equal "parts_0000.jsonl", wide_doc.metadata["hf_part"]
      assert_equal 31_438, wide_doc.metadata["hf_offset"]
    end
  end

  def test_all_scope_part_missing_its_sha_pin_raises_and_keeps_nothing
    stub_upstream(parts: { "parts_0000.jsonl" => part_bytes.byteslice(0, 13_161) })
    Dir.mktmpdir do |dir|
      work = File.join(dir, "work")
      error = assert_raises(Nabu::FetchError) { adapter(selection: all_scope_selection(dir)).fetch(work) }
      assert_match(/parts_0000\.jsonl misses its sha256 pin/, error.message)
      assert_empty Dir.glob(File.join(work, "parts", "*"))
    end
  end

  def test_all_scope_groups_a_manuscripts_digitizations_into_one_document
    second = File.binread(File.join(FIXTURES, "sample", "Q240708.jsonl"))
    tree = JSON.parse(File.read(File.join(FETCH, "tree.json")))
    tree << { "type" => "file", "path" => "parts_0001.jsonl", "size" => second.bytesize,
              "lfs" => { "oid" => Digest::SHA256.hexdigest(second), "size" => second.bytesize } }
    stub_upstream(parts: { "parts_0000.jsonl" => part_bytes, "parts_0001.jsonl" => second })
    stub_request(:get, ADAPTER::TREE_URL).to_return(status: 200, body: JSON.generate(tree))
    Dir.mktmpdir do |dir|
      wide = adapter(selection: all_scope_selection(dir))
      work = File.join(dir, "work")
      wide.fetch(work)
      refs = wide.discover(work).to_a
      assert_equal [CHANTILLY, DOUAI, ANGERS, CAMBRAI], refs.map(&:id)
      doc = wide.parse(refs.last)
      assert_equal 2, doc.metadata["digitizations"]
      assert_equal ["#{CAMBRAI}:1", "#{CAMBRAI}:2", "#{CAMBRAI}:3", "#{CAMBRAI}:m1",
                    "#{CAMBRAI}:d2.1", "#{CAMBRAI}:d2.2", "#{CAMBRAI}:d2.3", "#{CAMBRAI}:d2.m1"], doc.map(&:urn)
    end
  end

  # --- discovery ----------------------------------------------------------------

  def test_discovers_the_selection_in_its_order
    assert_equal [CHANTILLY, DOUAI, ANGERS, CAMBRAI], documents.keys
  end

  def test_a_clean_fixture_has_no_skips
    skips = adapter.discovery_skips(FIXTURES)
    assert_equal 0, skips.skipped_by_rule
    assert_equal 0, skips.unrecognized
  end

  def test_a_selected_manuscript_not_held_is_unrecognized
    Dir.mktmpdir do |dir|
      FileUtils.cp_r(Dir.glob(File.join(FIXTURES, "{selection.json,sample}")), dir)
      FileUtils.rm(File.join(dir, "sample", "Q209840.jsonl"))
      skips = adapter.discovery_skips(dir)
      assert_equal 1, skips.unrecognized
      assert_includes skips.notes, "sample/Q209840.jsonl: selected, not held"
      assert_equal [CHANTILLY, DOUAI, CAMBRAI], adapter.discover(dir).map(&:id)
    end
  end

  def test_an_unfetched_workdir_yields_nothing
    Dir.mktmpdir { |dir| assert_empty adapter.discover(dir).to_a }
  end

  # --- passages -----------------------------------------------------------------

  def test_main_text_rides_in_blocks_of_twenty_upstream_lines
    cambrai = documents.fetch(CAMBRAI)
    assert_equal ["#{CAMBRAI}:1", "#{CAMBRAI}:2", "#{CAMBRAI}:3", "#{CAMBRAI}:m1"], cambrai.map(&:urn)
    first = cambrai.first
    assert first.text.start_with?("INEBTCANTICA CANTICO\nRUN PDEST SYRAS SURIN IS\nsculetur me osculo oris sui"),
           first.text[0, 60]
    assert_equal 20, first.text.lines.size
    assert_equal({ "lines" => "1-20" }, first.annotations)
    assert_equal({ "lines" => "41-55" }, cambrai.to_a[2].annotations)
  end

  def test_the_margin_zone_rides_after_the_main_text
    margin = documents.fetch(CAMBRAI).to_a.last
    assert_equal "sigragoga", margin.text
    assert_equal({ "zone" => "margin", "lines" => "1-1" }, margin.annotations)
    chantilly = documents.fetch(CHANTILLY).to_a.last
    assert_equal "#{CHANTILLY}:m1", chantilly.urn
    assert chantilly.text.start_with?("Cest une ma\n"), chantilly.text
  end

  def test_the_noise_rides_as_recognized_and_nfc
    angers = documents.fetch(ANGERS).first.text
    assert angers.start_with?("IIIINMMNII MIMIIIIILSMIMIIINMM"), "uncorrected HTR kept verbatim"
    assert_includes angers, "ꝑ omnia scła"
    assert_equal(17, documents.fetch(CHANTILLY).count { |p| !p.urn.include?(":m") })
  end

  # --- language -----------------------------------------------------------------

  def test_french_rides_old_or_middle_french_by_the_witness_date
    assert_equal "fro", documents.fetch(CHANTILLY).language, "1301–1400"
    assert_equal "frm", documents.fetch(DOUAI).language, "1401–1425"
    assert(documents.fetch(DOUAI).all? { |p| p.language == "frm" })
    assert_equal "lat", documents.fetch(ANGERS).language
    assert_equal "lat", documents.fetch(CAMBRAI).language
  end

  def test_the_language_rule
    row = ->(codes, cls = "Massively Latin") { { "language_normalized" => codes, "language_categorized" => cls } }
    assert_equal "lat", ADAPTER.language_for(row.call(["lat"]), [1201, 1300])
    assert_equal "fro", ADAPTER.language_for(row.call(["fre"]), [1301, 1500]), "a straddler rides the ancestor fro"
    assert_equal "frm", ADAPTER.language_for(row.call(["fre"]), [1400, 1600])
    assert_equal "frm", ADAPTER.language_for(row.call(["fre"]), [1351, 1351]), "after the 1330 seam"
    assert_equal "frm", ADAPTER.language_for(row.call(["fre"]), [1363, 1581]), "inside frm's [1330, 1600]"
    assert_equal "fro", ADAPTER.language_for(row.call(["fre"]), [1320, 1350]), "a straddler of 1330 rides fro"
    assert_equal "fro", ADAPTER.language_for(row.call(["fre"]), [1301, 1330]), "closing at the seam: fro"
    assert_equal "fro", ADAPTER.language_for(row.call(["fre"]), [1250, nil])
    assert_equal "ita", ADAPTER.language_for(row.call(["ita"], "Massively Other"), [1401, 1500])
    assert_equal "frm", ADAPTER.language_for(row.call(%w[fre lat], "Truly French"), [1450, 1460]),
                 "several catalogue codes: the text class decides"
    assert_equal "lat", ADAPTER.language_for(row.call(%w[fre lat], "Ambiguous"), [1450, 1460])
    assert_equal "ces", ADAPTER.language_for(row.call(%w[ces heb], "Massively Other"), [1401, 1500])
    assert_equal "und", ADAPTER.language_for(row.call(["fre/ita"], "Ambiguous"), [1401, 1500])
    assert_equal "und", ADAPTER.language_for(row.call([], "Ambiguous"), [1401, 1500])
  end

  # --- axes ---------------------------------------------------------------------

  def test_the_row_mines_the_axes
    doc = documents.fetch(CAMBRAI)
    meta = doc.metadata
    assert_equal "Cambrai. Médiathèque d'agglomération, Ms. 365", doc.title
    assert_equal "machine-htr", meta["text_nature"]
    assert_match(/Uncorrected HTR/, meta["text_note"])
    assert_equal({ "not_before" => 801, "not_after" => 900, "raw" => "notBefore 801, notAfter 900" }, meta["date"])
    assert_equal "Cambrai. Médiathèque d'agglomération, Ms. 365", meta["shelfmark"]
    assert_equal ["Cambrai", "Médiathèque d'agglomération"], meta.values_at("holding_place", "holding_library")
    assert_equal "https://data.biblissima.fr/entity/Q240708", meta["biblissima_id"]
    assert_equal "https://api.irht.cnrs.fr/ark:/63955/fke8zin8l7qi/manifest.json", meta["iiif_manifest"]
    assert_equal [["lat"], "lat", "Massively Latin"],
                 meta.values_at("language_normalized", "language_source", "language_categorized")
    assert_equal [309, 55, 3, 1], meta.values_at("tokens", "lines", "pages", "margin_lines")
    assert_equal ["parts_0000.jsonl", 31_438], meta.values_at("hf_part", "hf_offset")
    assert_nil meta["place"], "the holding library is the present location, never a place claim"
  end

  def test_a_department_stays_in_the_shelfmark
    assert_equal ["Paris", "Bibliothèque nationale de France"],
                 ADAPTER.holding("Paris. Bibliothèque nationale de France, Département des manuscrits, Latin 10561")
    assert_equal [nil, "Somewhere"], ADAPTER.holding("Somewhere, 12")
  end
end
