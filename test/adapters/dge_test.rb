# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# DGE — the dictionary-shelf mirror of AdapterConformance (the
# Bailly/AED stance): manifest and licence class, discover (nothing before
# a fetch), the rejected grain skipped by rule, discover→parse round-trip,
# id uniqueness/stability, NFC, the DictionaryLoader idempotency contract,
# define beside LSJ with citations resolving to a held text, and the
# pinned git fetch (local upstream only). Fixture: trimmed real volume
# files (see test/fixtures/dge/README.md).
class DgeTest < Minitest::Test
  include StoreTestDB

  FIXTURES = Nabu::TestSupport.fixtures("dge")
  ADAPTER = Nabu::Adapters::Dge

  def adapter = ADAPTER.new
  def refs = adapter.discover(FIXTURES).to_a
  def entries = refs.flat_map { |ref| adapter.parse(ref).to_a }
  def entry(id) = (@entries ||= entries).find { |e| e.entry_id == id }

  # --- manifest + content kind ----------------------------------------------------

  def test_manifest_is_non_commercial_and_quotes_the_tei_header_licence
    manifest = ADAPTER.manifest
    assert_equal "dge", manifest.id
    assert_equal "nc", manifest.license_class
    assert_match(/CC BY-NC-SA 3\.0 ES/, manifest.license)
    assert_match(/Non-Commercial: We want to encourage scholarly and scientific use/, manifest.license,
                 "the teiHeader <licence>, verbatim")
    assert_equal "https://github.com/dge-csic/xdge_xml", manifest.upstream_url
    assert_equal "dge-tei", manifest.parser_family
    assert_equal :dictionary, ADAPTER.content_kind
  end

  # --- discover --------------------------------------------------------------------

  def test_discover_yields_one_ref_per_volume_in_volume_order
    assert_equal %w[dge:xdge1.xml dge:xdge2.xml dge:xdge8.xml], refs.map(&:id)
    assert_equal(%w[1 2 8], refs.map { |r| r.metadata.fetch("volume") })
    assert(refs.all? { |r| r.source_id == "dge" })
  end

  def test_discover_yields_nothing_before_a_first_fetch
    Dir.mktmpdir { |empty| assert_empty adapter.discover(empty).to_a }
  end

  def test_the_rendering_specimen_is_skipped_by_rule
    skips = adapter.discovery_skips(FIXTURES)
    assert_equal 1, skips.skipped_by_rule
    assert_equal 1, skips.notes.size
    assert_match(/\Amonstre_css\.xml: skipped by rule — the encoders' rendering specimen/, skips.notes.first)
    refute_includes refs.map(&:id), "dge:monstre_css.xml"
  end

  # --- parse -------------------------------------------------------------------------

  def test_each_volume_parses_into_a_grc_dictionary_document
    documents = refs.map { |ref| adapter.parse(ref) }
    assert(documents.all? { |d| d.is_a?(Nabu::DictionaryDocument) && d.slug == "dge" && d.language == "grc" })
    assert_equal [8, 3, 2], documents.map(&:size)
  end

  def test_entry_ids_are_unique_and_stable_across_independent_passes
    first = entries.map(&:entry_id)
    assert_equal 13, first.size
    assert_equal first.uniq, first
    assert_equal first, entries.map(&:entry_id)
  end

  def test_output_is_nfc
    entries.each do |e|
      [e.entry_id, e.key_raw, e.headword, e.body, e.gloss].compact.each { |text| assert text.unicode_normalized?(:nfc) }
    end
  end

  def test_a_full_article_headword_gloss_and_senses
    e = entry("ἀγκών")
    assert_equal "ἀγκών", e.headword
    assert_equal "αγκων", e.headword_folded
    assert_equal "codo", e.gloss
    assert_equal({ "pos" => "subst" }, e.annotations)
    assert e.body.start_with?("ἀγκών -ῶνος, ὁ [dat. plu. ἀγκάσι Opp. H. 2.315")
    assert_includes e.body, "\n1 codo χερμαδίῳ ἀγκῶνα τυχὼν μέσον Il. 5.582, cf. 20.479,"
  end

  def test_supplied_references_stay_out_of_the_body_but_label_the_citation
    e = entry("ἀγκών")
    assert_includes e.body, "Il. 5.582, cf. 20.479", "the print elides the title after cf."
    assert_includes e.citations.map(&:label), "Il. 20.479", "the encoders' supplied title labels the citation"
  end

  def test_homograph_number_and_gloss_dot_leave_the_headword
    assert_equal(["1 ἄεδνος", "ἄεδνος", "αεδνοσ"], entry("ἄεδνος1").then do |e|
      [e.key_raw, e.headword, e.headword_folded]
    end)
    gloss = entry("ἀαδεῖν")
    assert_equal ["ἀαδεῖν·", "ἀαδεῖν", "ααδειν"], [gloss.key_raw, gloss.headword, gloss.headword_folded]
    assert_nil gloss.gloss, "a lexicographers' gloss explains in Greek, not with a <def>"
    assert_equal({ "entry_type" => "gloss" }, gloss.annotations)
  end

  def test_a_mycenaean_entry_keeps_its_asterisk_and_folds_without_it
    e = entry("ἀϜαλαλκάνα")
    assert_equal "*ἀϜαλαλκάνα", e.headword
    assert_equal "αϝαλαλκανα", e.headword_folded
    assert_includes e.body, "DMic. a-wa-ra-ka-na (??)."
    assert_empty e.citations, "the Linear B transcription is no text citation"
    assert_equal({ "entry_type" => "dmic" }, e.annotations)
  end

  def test_cross_reference_stubs_point_at_their_headword
    xr = entry("ἄλλᾳ").crossrefs
    assert_equal 1, xr.size
    assert_equal ["see", "v. ἄλλῃ", "ἄλλῃ", "αλλη"],
                 [xr.first.kind, xr.first.label, xr.first.target, xr.first.target_folded]
    assert_equal %w[cf. cf. cf.], entry("ἀ-2").crossrefs.map(&:kind)
    assert_empty entry("ἀγκών").crossrefs, "the in-entry sense pointer (II 5) names no headword"
  end

  # --- citations ---------------------------------------------------------------------

  def test_mapped_references_mint_citation_rows
    assert_equal(96, entries.sum { |e| e.citations.size })
    homer = entry("ἀγκών").citations.find { |c| c.label == "Il. 5.582" }
    assert_equal ["urn:cts:greekLit:tlg0012.tlg001", "5.582"], [homer.cts_work, homer.citation]
    metaph = entry("Α").citations.find { |c| c.label == "Arist. Metaph. 985b16" }
    assert_equal ["urn:cts:greekLit:tlg0086.tlg025", "985b"], [metaph.cts_work, metaph.citation]
  end

  def test_an_elided_reference_in_volume_8_inherits_the_previous_author_and_title
    labels = entry("ἐξαφίημι").citations.map { |c| [c.label, c.cts_work, c.citation] }
    assert_includes labels, ["Arist. HA 568a14", "urn:cts:greekLit:tlg0086.tlg014", "568a"]
  end

  def test_unmapped_references_mint_no_row_but_read_in_the_body
    e = entry("Α")
    refute(e.citations.any? { |c| c.label.start_with?("IG") })
    assert_includes e.body, "IG 92.718.11 (Calio V a.C.)"
  end

  # --- DictionaryLoader + define ---------------------------------------------------------

  def load_shelves(db)
    lexica = Nabu::Store::Source.create(slug: "lexica", name: "Perseus Lexica", adapter_class: "Nabu::Adapters::Lexica",
                                        license: "CC BY-SA 4.0", license_class: "attribution", enabled: false)
    Nabu::Store::DictionaryLoader.new(db: db, source: lexica)
                                 .load_from(Nabu::Adapters::Lexica.new, workdir: Nabu::TestSupport.fixtures("lexica"))
    Nabu::Store::DictionaryLoader.new(db: db, source: dge_source)
  end

  def dge_source
    Nabu::Store::Source.create(slug: "dge", name: ADAPTER.manifest.name, adapter_class: "Nabu::Adapters::Dge",
                               license: ADAPTER.manifest.license, license_class: "nc",
                               upstream_url: ADAPTER.manifest.upstream_url, enabled: false)
  end

  def test_loading_the_fixture_twice_is_idempotent_with_stable_urns
    db = store_test_db
    loader = Nabu::Store::DictionaryLoader.new(db: db, source: dge_source)
    first = loader.load_from(adapter, workdir: FIXTURES)
    assert_equal 13, first.added
    assert_equal 0, first.errored
    second = loader.load_from(adapter, workdir: FIXTURES)
    assert_equal 0, second.added
    assert_equal 13, second.skipped
    assert_equal 13, db[:dictionary_entries].count
    assert_equal [1], db[:dictionary_entries].select_map(:revision).uniq
    row = db[:dictionary_entries].where(entry_id: "ἀγκών").first
    assert_equal "urn:nabu:dict:dge:ἀγκών", row[:urn]
    assert_equal 25, db[:dictionary_citations].where(dictionary_entry_id: row[:id]).count
  end

  def test_define_shows_the_dge_entry_beside_bailly_and_resolves_a_held_citation
    db = store_test_db
    load_shelves(db).load_from(adapter, workdir: FIXTURES)
    bailly = Nabu::Store::Source.create(slug: "bailly", name: "Bailly", adapter_class: "Nabu::Adapters::Bailly",
                                        license_class: "nc", enabled: false)
    Nabu::Store::DictionaryLoader.new(db: db, source: bailly)
                                 .load_from(Nabu::Adapters::Bailly.new, workdir: Nabu::TestSupport.fixtures("bailly"))
    texts = Nabu::Store::Source.create(slug: "texts", name: "Texts", adapter_class: "TestAdapter",
                                       license_class: "attribution")
    iliad = Nabu::Store::Document.create(source_id: texts.id, urn: "urn:cts:greekLit:tlg0012.tlg001.perseus-grc2",
                                         title: "Iliad", language: "grc", content_sha256: "x", revision: 1,
                                         withdrawn: false)
    Nabu::Store::Passage.create(document_id: iliad.id, urn: "#{iliad.urn}:5.582", sequence: 0, language: "grc",
                                text: "τ", text_normalized: "τ", content_sha_raw: "x", revision: 1)
    define = Nabu::Query::Define.new(catalog: db, lects: nil)

    shared = define.run("αιακτος", lang: "grc", limit: 20)
    assert_equal %w[bailly dge], shared.map(&:dictionary_slug).sort, "one folded query reaches both Greek shelves"
    assert_equal "llorado", shared.find { |r| r.dictionary_slug == "dge" }.gloss

    hit = define.run("ἀγκών", lang: "grc").find { |r| r.dictionary_slug == "dge" }
    refute_nil hit
    assert_equal %w[ἀγκών codo nc], [hit.headword, hit.gloss, hit.license_class]
    homer = hit.citations.find { |c| c.label == "Il. 5.582" }
    assert_equal "urn:cts:greekLit:tlg0012.tlg001.perseus-grc2:5.582", homer.resolved_urn
    assert_nil hit.citations.find { |c| c.label == "E. Cyc. 563" }.resolved_urn, "an unheld work stays unresolved"
  end

  # --- registry ---------------------------------------------------------------------------

  def test_registry_row_exists_unwired_with_manual_sync_policy
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    row = registry["dge"]
    refute_nil row
    assert_equal ADAPTER, row.adapter_class
    refute row.wired, "wired: false until the first real sync is verified"
    assert_equal "manual", row.sync_policy
  end

  # --- fetch ------------------------------------------------------------------------------

  def test_fetch_accepts_the_pinned_commit_and_stays_in_the_sparse_cone
    with_local_upstream do |repo_url, sha|
      Dir.mktmpdir do |root|
        workdir = File.join(root, "work")
        report = ADAPTER.new(repo_url: repo_url, pinned_sha: sha).fetch(workdir)
        assert_equal sha, report.sha
        assert File.file?(File.join(workdir, "xdge1.xml"))
        refute File.exist?(File.join(workdir, "html")), "the rendered views stay outside the cone"
      end
    end
  end

  def test_fetch_stops_loudly_when_upstream_drifts_from_the_pin
    with_local_upstream do |repo_url, sha|
      Dir.mktmpdir do |root|
        error = assert_raises(Nabu::FetchError) do
          ADAPTER.new(repo_url: repo_url, pinned_sha: "0" * 40).fetch(File.join(root, "work"))
        end
        assert_includes error.message, sha[0, 12]
        assert_includes error.message, "pinned"
      end
    end
  end

  def test_the_pin_is_the_repositorys_last_commit
    assert_equal "8118ff7d9b21684276d774e92578bf777e2eedd2", ADAPTER::PINNED_SHA
    assert_equal ["/*.xml", "/README.md"], ADAPTER::SPARSE_PATHS
  end

  private

  def with_local_upstream
    Dir.mktmpdir do |upstream|
      FileUtils.cp(Dir.glob(File.join(FIXTURES, "*.xml")), upstream)
      FileUtils.mkdir_p(File.join(upstream, "html"))
      File.write(File.join(upstream, "html", "xdge1.html"), "<html/>")
      Nabu::Shell.run("git", "-C", upstream, "init", "--quiet", "--initial-branch=main")
      Nabu::Shell.run("git", "-C", upstream, "add", ".")
      Nabu::Shell.run("git", "-C", upstream, "-c", "user.email=t@e.st", "-c", "user.name=t",
                      "commit", "--quiet", "-m", "tei")
      yield upstream, Nabu::Shell.run("git", "-C", upstream, "rev-parse", "HEAD").strip
    end
  end
end
