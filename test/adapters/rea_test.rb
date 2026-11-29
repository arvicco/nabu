# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "digest"

# ReA adapter tests: the Referenzkorpus Altdeutsch 1.2 relANNIS download
# read through RelannisParser. Fixtures are four real corpora trimmed to
# seven ANNIS documents (test/fixtures/rea/README.md): a Murbach hymn and
# its Latin source (the -lat sibling, verse grain qualified by strophe),
# two Altniederfränkische Psalmen pieces and the Old Saxon coin legend
# from the Kleinere Altsächsische Denkmäler (a numbered text and a
# monument; verse and line grains), and Notker's Psalter glosses with the
# corpus's one empty ANNIS document (skipped by rule). Every corpus keeps
# its ANNIS furniture files — the rejected grain, counted in
# discovery_skips. Includes the shared AdapterConformance suite.
class ReaTest < Minitest::Test
  include AdapterConformance
  include StoreTestDB

  FIXTURES = Nabu::TestSupport.fixtures("rea")
  ZIP_URL = Nabu::Adapters::Rea::ZIP_URL
  REA = Nabu::Adapters::Rea

  ALL_URNS = %w[
    urn:nabu:rea:AnfP urn:nabu:rea:MI_Muenzinschrift urn:nabu:rea:Murbacher_Hymnen
    urn:nabu:rea:Murbacher_Hymnen-lat urn:nabu:rea:Z-Notker-Psalmen-Glossen
  ].freeze

  def conformance_adapter = REA.new
  def conformance_workdir = FIXTURES
  def conformance_expected_source_id = "rea"

  # --- manifest ---------------------------------------------------------------

  def test_manifest_records_the_laudatio_licence
    manifest = REA.manifest
    assert_equal "rea", manifest.id
    assert_equal "nc", manifest.license_class
    assert_match(%r{creativecommons\.org/licenses/by-nc-sa/3\.0/}, manifest.license)
    assert_match(/Open Source Projekt, CC-BY-NC-SA 3\.0\./, manifest.license)
    assert_equal "relannis", manifest.parser_family
  end

  def test_the_extraction_is_a_declared_materialization
    assert_equal ["corpora"], REA.materialized_paths
    assert_equal :http_zip, REA.remote_probe_strategy
    assert_equal ZIP_URL, REA.http_probe_targets.first.zip_url
  end

  # --- discovery --------------------------------------------------------------

  def test_discover_mints_one_document_per_upstream_text
    assert_equal ALL_URNS, REA.new.discover(FIXTURES).map(&:id)
  end

  def test_the_numbered_pieces_of_a_text_are_its_divisions
    ref = REA.new.discover(FIXTURES).find { |r| r.id == "urn:nabu:rea:AnfP" }
    assert_equal %w[AnfP_53 AnfP_3], ref.metadata["divisions"]
    assert ref.metadata["numbered"]
  end

  def test_monument_naming_rules
    assert_equal "AnfP", REA.siglum("AnfP_53")
    assert_equal "FH", REA.siglum("FH_27_Freckenhorster_Heberegister_HsK")
    assert_nil REA.siglum("GGB1_SangallerBeichte_I")
    assert_nil REA.siglum("WM1_Wuerzburger_Markbeschreibung_1")
    assert_nil REA.siglum("MI_Muenzinschrift")
  end

  def test_latin_divisions_take_their_partners_names
    assert_equal "B_13", REA.latin_division("B_13_lat")
    assert_equal "B_0", REA.latin_division("B_0_J")
    assert_equal "T_Tat155", REA.latin_division("T_TatianLatein_(155)")
    assert_equal "T_Tat7", REA.latin_division("T_Tatianlatein_(7)")
    assert_equal "I_DeFide_heading", REA.latin_division("I_DeFide_heading_lat")
    assert_equal "MH_Murb.H.XXVa", REA.latin_division("MH_Murb.H.XXVaGK")
  end

  def test_discovery_counts_the_annis_furniture_as_skipped_by_rule
    skips = REA.new.discovery_skips(FIXTURES)
    assert_equal 38, skips.skipped_by_rule, "4 corpora × (text, component, rank, edge_annotation, " \
                                            "resolver_vis_map) + 18 ExtData files"
    assert_equal 0, skips.unrecognized
    assert(skips.notes.any? { |note| note.include?("ExtData/") })
  end

  def test_a_non_relannis_directory_is_unrecognized
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "corpora", "stray"))
      File.write(File.join(dir, "corpora", "stray", "readme.txt"), "x")
      skips = REA.new.discovery_skips(dir)
      assert_equal 1, skips.unrecognized
      assert_empty REA.new.discover(dir).to_a
    end
  end

  def test_an_empty_workdir_discovers_nothing
    Dir.mktmpdir { |dir| assert_empty REA.new.discover(dir).to_a }
  end

  # --- parse: grains, text, annotation ------------------------------------------

  def test_a_monument_is_cut_at_its_manuscript_lines
    document = parse("urn:nabu:rea:MI_Muenzinschrift")
    assert_equal "osx", document.language
    assert_equal "Altsächsische Münzinschrift", document.title
    assert_equal %w[1 2 3], tails(document)
    assert_equal "HIR STEID TE BISCOP", document.to_a.last.text
    assert_equal({ "line" => "3", "page" => "Schr174" }, document.to_a.last.annotations["ref"])
  end

  def test_a_numbered_text_cites_division_and_unit
    document = parse("urn:nabu:rea:AnfP")
    assert_equal "Altniederfränkische Psalmen", document.title
    assert_equal 17, document.count
    assert_equal %w[AnfP_3.u1 AnfP_3.1 AnfP_3.u2 AnfP_3.2], tails(document).first(4),
                 "AnfP_3 is cut at its verses; the heading and the verse number between verses are u-runs"
    assert_equal "AnfP_53.30", tails(document)[8], "AnfP_53 carries no verse numbers: its manuscript lines"
    assert_equal "AnfP_3.u3", tails(document)[7], "the closing stop no verse covers"
    assert_equal "Psalm III. 2.", document.first.text
  end

  def test_tokens_carry_the_word_annotation
    passage = parse("urn:nabu:rea:AnfP").find { |p| p.urn.end_with?(":AnfP_3.1") }
    token = passage.annotations["tokens"].first
    assert_equal "Druftin", token["form"]
    assert_equal "drohtin", token["lemma"]
    assert_equal "NA", token["pos"]
    assert_equal "SG_VOC", token["inflection"]
    assert_equal "A_MASC", token["inflection_class"]
    assert_equal "Herr", token["gloss"], "upstream's Modern German translation of the word"
    assert_equal "osx", token["lang"]
  end

  def test_the_gloss_reaches_the_token_gloss_registry
    token = parse("urn:nabu:rea:AnfP").find { |p| p.urn.end_with?(":AnfP_3.1") }.annotations["tokens"].first
    assert_equal "Herr", Nabu::Query::TokenGlosses.gloss(token, source: "rea")
  end

  def test_the_inflection_decodes_through_the_morph_facets
    token = parse("urn:nabu:rea:AnfP").find { |p| p.urn.end_with?(":AnfP_3.1") }.annotations["tokens"].first
    assert_equal({ "number" => "sing", "case" => "voc" }, Nabu::Query::MorphFacets.features(token, source: "rea"))
  end

  def test_the_edition_rendering_rides_when_it_differs
    passage = parse("urn:nabu:rea:AnfP").find { |p| p.urn.end_with?(":AnfP_3.1") }
    assert passage.text.start_with?("Druftin ciu gemanegfeldide")
    assert passage.annotations["edition"].start_with?("Druftinciu gemanohfeldide"),
           "the printed edition's word division, kept beside the token layer"
  end

  def test_clauses_ride_the_spans_lane
    passage = parse("urn:nabu:rea:MI_Muenzinschrift").to_a.last
    assert_equal [{ "type" => "clause", "node" => "131147", "ranges" => [[0, 3]], "clause" => "CF_U_M" }],
                 passage.annotations["spans"]
    first = parse("urn:nabu:rea:MI_Muenzinschrift").first
    assert first.annotations["spans"].first["partial"], "a clause running past the passage is marked partial"
  end

  def test_a_repeating_verse_number_is_qualified_by_its_strophe
    document = parse("urn:nabu:rea:Murbacher_Hymnen")
    assert_equal "goh", document.language
    assert_equal 12, document.count
    assert_equal "MH_Murb.H.XI.1.1", tails(document).first
    assert_equal "MH_Murb.H.XI.3.4", tails(document).last
    assert_equal "kauuissa habente antreitida", document.first.text
  end

  def test_the_latin_source_is_a_suffix_equal_sibling
    german = parse("urn:nabu:rea:Murbacher_Hymnen")
    latin = parse("urn:nabu:rea:Murbacher_Hymnen-lat")
    assert_equal "lat", latin.language
    assert_equal "urn:nabu:rea:Murbacher_Hymnen", latin.metadata["parallel_of"]
    assert_equal tails(german), tails(latin)
    assert_equal "Certum tenentes ordinem", latin.first.text
  end

  def test_an_empty_annis_document_is_skipped_by_rule
    document = parse("urn:nabu:rea:Z-Notker-Psalmen-Glossen")
    assert_equal [{ "name" => "N_Ps_Glossen_32_99", "reason" => "no text segment (an empty ANNIS document)" }],
                 document.metadata["skipped_divisions"]
    assert_equal %w[N_Ps_Glossen_33_105.12 N_Ps_Glossen_33_105.23 N_Ps_Glossen_33_105.u1], tails(document)
    assert_equal "râtis", document.to_a.last.text, "a word the edition layer omits is still text"
  end

  def test_passage_language_is_the_word_majority
    passage = parse("urn:nabu:rea:AnfP").find { |p| p.urn.end_with?(":AnfP_3.1") }
    langs = passage.annotations["tokens"].filter_map { |t| t["lang"] }
    assert_includes langs, "goh", "the piece mixes a Franconian word"
    assert_equal "osx", passage.language
  end

  # --- mined axes ---------------------------------------------------------------

  def test_document_metadata_mines_every_upstream_field
    meta = parse("urn:nabu:rea:Murbacher_Hymnen").metadata
    assert_equal "ahd.", meta["language_label"]
    assert_equal "alem.", meta["dialect"]
    assert_equal "obd.", meta["language_area"]
    assert_equal "Vers", meta["form"]
    assert_equal "Religion", meta["topic"]
    assert_equal "Oxford, Bodleian Library", meta["depository"]
    assert_equal({ "not_before" => 800, "not_after" => 850, "raw" => "9.1" }, meta["date"])
    assert_equal "DDD-AD-Murbacher_Hymnen", meta["corpus"]
  end

  def test_date_envelopes_read_the_century_grid
    assert_equal({ "not_before" => 800, "not_after" => 1000, "raw" => "9-10" }, REA.date_envelope("9-10"))
    assert_equal({ "not_before" => 1050, "not_after" => 1150, "raw" => "11.2-12.1" },
                 REA.date_envelope("11.2-12.1"))
    assert_equal({ "not_before" => 850, "not_after" => 1000, "raw" => "M: 9.2; C: 10.2" },
                 REA.date_envelope("M: 9.2; C: 10.2"), "two manuscripts' claims: the union")
    assert_equal({ "raw" => "um 900" }, REA.date_envelope("um 900"))
    assert_nil REA.date_envelope("")
  end

  def test_language_labels_name_the_first_language
    assert_equal "goh", REA.language_for("ahd.")
    assert_equal "goh", REA.language_for("spätahd./frühmhd.")
    assert_equal "goh", REA.language_for("ahd.lat")
    assert_equal "osx", REA.language_for("as.lat")
    assert_equal "osx", REA.language_for("as.ags")
    assert_equal "lat", REA.language_for("lat.")
    assert_nil REA.language_for("mhd.")
  end

  def test_an_unknown_language_label_quarantines
    Dir.mktmpdir do |dir|
      FileUtils.cp_r(File.join(FIXTURES, "corpora"), dir)
      table = File.join(dir, "corpora", "DDD-AD-Murbacher_Hymnen", "corpus_annotation.annis")
      File.write(table, File.read(table).sub("\tlanguage\tahd.", "\tlanguage\tmhd."))
      adapter = REA.new
      ref = adapter.discover(dir).find { |r| r.id == "urn:nabu:rea:Murbacher_Hymnen" }
      error = assert_raises(Nabu::ParseError) { adapter.parse(ref) }
      assert_match(/"mhd\." names no known language/, error.message)
    end
  end

  # --- fetch (WebMock only) -------------------------------------------------------

  def test_fetch_verifies_the_pin_unpacks_and_extracts_the_corpora
    body = stub_zip_body
    stub_request(:get, ZIP_URL).to_return(status: 200, body: body, headers: { "Content-Type" => "application/zip" })
    Dir.mktmpdir do |workdir|
      adapter = REA.new(pin: Digest::SHA256.hexdigest(body))
      report = adapter.fetch(workdir)
      assert_equal Digest::SHA256.hexdigest(body), report.sha
      assert File.file?(File.join(workdir, REA::INNER_ZIP)), "upstream's inner zip is the unpacked tree"
      assert_equal ALL_URNS, adapter.discover(workdir).map(&:id)
      refute Dir.exist?(File.join(workdir, ".rea-extract")), "the staging dir is cleaned up"
    end
  end

  def test_fetch_aborts_on_a_sha_pin_mismatch_with_the_tree_untouched
    stub_request(:get, ZIP_URL).to_return(status: 200, body: stub_zip_body)
    Dir.mktmpdir do |workdir|
      error = assert_raises(Nabu::FetchError) { REA.new.fetch(workdir) }
      assert_match(/sha256 pin/, error.message)
      assert_empty Dir.children(workdir)
    end
  end

  def test_fetch_wraps_http_failure_in_fetch_error
    stub_request(:get, ZIP_URL).to_return(status: 500)
    Dir.mktmpdir { |workdir| assert_raises(Nabu::FetchError) { REA.new.fetch(workdir) } }
  end

  # --- idempotency ------------------------------------------------------------------

  def test_loading_the_fixture_set_twice_is_idempotent
    db = store_test_db
    source = Nabu::Store::Source.create(slug: "rea", name: "ReA", adapter_class: "Nabu::Adapters::Rea",
                                        license_class: "nc")
    first = Nabu::Store::Loader.new(db: db, source: source).load_from(REA.new, workdir: FIXTURES)
    assert_equal 5, first.added
    assert_equal 0, first.errored
    assert_equal 47, db[:passages].count, "17 + 3 + 12 + 12 + 3"

    second = Nabu::Store::Loader.new(db: db, source: source).load_from(REA.new, workdir: FIXTURES)
    assert_equal 0, second.errored
    assert_equal 5, second.skipped
    assert_equal 47, db[:passages].count
    assert_equal [1], db[:passages].distinct.select_map(:revision)
  end

  private

  def parse(urn)
    adapter = REA.new
    ref = adapter.discover(FIXTURES).find { |candidate| candidate.id == urn }
    refute_nil ref, "expected discover to yield #{urn}"
    adapter.parse(ref)
  end

  def tails(document) = document.map { |passage| passage.urn.delete_prefix("#{document.urn}:") }

  # The download's shape: a zip holding relannis/<inner zip>, the inner
  # zip holding corpora/<corpus>/….
  def stub_zip_body
    Dir.mktmpdir do |dir|
      inner_root = File.join(dir, "inner")
      FileUtils.mkdir_p(inner_root)
      FileUtils.cp_r(File.join(FIXTURES, "corpora"), inner_root)
      outer_root = File.join(dir, "outer", "relannis")
      FileUtils.mkdir_p(outer_root)
      Nabu::Shell.run("zip", "-q", "-r", File.join(outer_root, REA::INNER_ZIP), "corpora", chdir: inner_root)
      zip_path = File.join(dir, "rea.zip")
      Nabu::Shell.run("zip", "-q", "-r", zip_path, "relannis", chdir: File.join(dir, "outer"))
      return File.binread(zip_path)
    end
  end
end
