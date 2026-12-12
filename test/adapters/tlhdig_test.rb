# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "digest"

# Nabu::Adapters::Tlhdig (P31-1): the Hittite corpus — TLHdig Beta 0.4 as
# one frozen Zenodo deposit (record 24373727; 78,999,594 bytes, md5
# a31a1ac9808ac77432466a910ed85969 verified against the record's own
# checksum at the re-pin, sha256-pinned in the adapter), 24,131
# per-manuscript AOxml files in 808 CTH folders. The fixture files were
# cut from Beta 0.3 and are byte-identical in 0.4 (but for the
# not-well-formed exemplar, which 0.4 no longer ships). Identity is the folder
# layout (urn:nabu:tlhdig:<cth>:<project>:<manuscript>); the candidate
# morphology is upstream's own hypothesis layer, so sources.yml registers
# lemma_tier: silver and only the disambiguated subset mints lemma keys.
#
# THE SYNERGY SEAM (measured, promised nothing): TLHdig mrp lemmas vs the
# starling-piet HITT reflex rows — 316 rows mint from the full canonical
# piet.dbf (306 distinct folded keys); 205 = 67.0% join the corpus-wide
# disambiguated TLHdig lemma keys (215 = 70.3% against all candidates).
# The fixture slice proves the seam end-to-end below (ḫūmant- lights a
# silver count through ReflexViews).
class TlhdigTest < Minitest::Test
  include AdapterConformance
  include StoreTestDB

  MERGED_URN = "urn:nabu:tlhdig:626:hfr:kbo.52.195+"
  DAMAGE_URN = "urn:nabu:tlhdig:433:besrit:kbo.43.277"

  ALL_URNS = [
    "urn:nabu:tlhdig:314:tlh:kub.4.8",
    DAMAGE_URN,
    MERGED_URN,
    "urn:nabu:tlhdig:786:hfr:kbo.20.119"
  ].freeze

  CORPUS_DIR = "TLHbasisONLINE25_1_ZENODO_Beta_03"

  def conformance_adapter
    Nabu::Adapters::Tlhdig.new
  end

  def conformance_workdir
    Nabu::TestSupport.fixtures("tlhdig")
  end

  def conformance_expected_source_id
    "tlhdig"
  end

  def adapter = conformance_adapter

  def workdir = conformance_workdir

  # -- manifest / probe -------------------------------------------------------

  def test_manifest_carries_the_prescribed_citation_verbatim
    manifest = Nabu::Adapters::Tlhdig.manifest
    assert_equal "attribution", manifest.license_class
    assert_includes manifest.license,
                    "Thesaurus Linguarum Hethaeorum digitalis, hethiter.net/: " \
                    "TLHdig – Beta Version 0.4 (Zenodo, 2026-11-19, doi:10.5281/zenodo.24373727)"
    assert_includes manifest.license, "cc-by-4.0"
    assert_equal "aoxml", manifest.parser_family
  end

  def test_probe_is_http_zip_against_the_zenodo_artifact
    assert_equal :http_zip, Nabu::Adapters::Tlhdig.remote_probe_strategy
    targets = Nabu::Adapters::Tlhdig.http_probe_targets
    assert_equal 1, targets.size
    assert_equal Nabu::Adapters::Tlhdig::ZIP_URL, targets.first.zip_url
    assert_nil targets.first.metadata_url, "the Zenodo API body carries volatile stats"
  end

  # -- discover: the folder layout is the catalog -----------------------------

  def test_discover_derives_identity_from_the_cth_folder_layout
    refs = adapter.discover(workdir).to_a
    assert_equal ALL_URNS, refs.map(&:id), "urn:nabu:tlhdig:<cth>:<project>:<manuscript>, sorted"
    merged = refs.find { |ref| ref.id == MERGED_URN }
    assert_equal({ "cth" => "626", "project" => "HFR" }, merged.metadata)
    relative = refs.map { |ref| ref.path.delete_prefix("#{File.expand_path(workdir)}/") }
    refute relative.any? { |path| path.include?("quarantine") },
           "only 'CTH *' folders are corpus shape (the fixture quarantine/ bin never discovers; " \
           "checked relative to the workdir so a 'quarantine' in the CHECKOUT path cannot " \
           "false-fail)"
  end

  def test_discover_yields_nothing_from_a_pre_fetch_workdir
    Dir.mktmpdir do |work|
      assert_empty adapter.discover(work).to_a
      assert_equal 0, adapter.discovery_skips(work).skipped_by_rule
    end
  end

  # The upstream reality this rule exists for: CTH 999_XML_TLH files the
  # byte-identical KUB 46.39+.xml in TWO project bins. First path-sorted
  # copy wins, the twin is censused; a NON-identical collision is damage
  # and raises.
  def test_a_byte_identical_urn_twin_skips_by_rule_censused
    Dir.mktmpdir do |work|
      seed_twin(work, second: fixture_bytes("CTH 433_XML_BESRIT/KBo 43.277.xml"))
      refs = adapter.discover(work).to_a
      assert_equal ["urn:nabu:tlhdig:999:tlh:kub.46.39+"], refs.map(&:id)
      assert refs.first.path.end_with?("BESRIT/KUB 46.39+.xml"), "the first path-sorted copy wins"
      skips = adapter.discovery_skips(work)
      assert_equal 1, skips.skipped_by_rule
      assert_equal 0, skips.unrecognized
    end
  end

  # P118-R4 S7 (the held-but-dark audit): Beta 0.3 ships KUB 31.116 twice —
  # the .xml and an EXTENSIONLESS later re-annotation the *.xml walk never
  # saw. The later-dated header wins; the older twin skips by rule.
  def test_an_extensionless_later_edit_supersedes_its_xml_twin
    edits = File.join(conformance_workdir, "edits")
    refs = adapter.discover(edits).to_a
    assert_equal ["urn:nabu:tlhdig:832:tlh:kub.31.116"], refs.map(&:id)
    assert refs.first.path.end_with?("CTH 832_XML_TLH/KUB 31.116"), "the 2025-06-10 edit is parsed"
    assert_equal 1, adapter.discovery_skips(edits).skipped_by_rule
    document = adapter.parse(refs.first)
    assert_equal 5, document.count, "the edit parses whole (5 tablet lines)"
  end

  # The header-date probe reads a fixed 8192-byte prefix; a cut that lands
  # inside a multibyte character (here "š" = \xC5\xA1 straddling the
  # boundary, behind ASCII padding in a comment after the real header)
  # left an invalid UTF-8 tail that raised ArgumentError from the header
  # regex — discovery died. The probe only reads ASCII dates, so the
  # severed tail is dropped and the later edit still wins.
  def test_a_header_probe_cut_mid_character_still_dates_the_twins
    Dir.mktmpdir do |work|
      dir = File.join(work, "CTH 832_XML_TLH")
      FileUtils.mkdir_p(dir)
      edit = fixture_bytes("edits/CTH 832_XML_TLH/KUB 31.116")
      cut = edit.index("</AOHeader>".b) + "</AOHeader>".bytesize
      head = edit.byteslice(0, cut) + "<!--".b
      padded = head + (" " * (8191 - head.bytesize)).b + "š-->".b + edit.byteslice(cut..)
      assert_equal 0xC5, padded.getbyte(8191), "the 8192-byte cut splits the character"
      File.binwrite(File.join(dir, "KUB 31.116"), padded)
      File.binwrite(File.join(dir, "KUB 31.116.xml"), fixture_bytes("edits/CTH 832_XML_TLH/KUB 31.116.xml"))

      refs = adapter.discover(work).to_a
      assert refs.first.path.end_with?("CTH 832_XML_TLH/KUB 31.116"), "the later edit still wins"
    end
  end

  def test_a_diverging_urn_collision_raises_instead_of_hiding_damage
    Dir.mktmpdir do |work|
      seed_twin(work, second: fixture_bytes("CTH 314_XML_TLH/KUB 4.8.xml"))
      error = assert_raises(Nabu::ParseError) { adapter.discover(work).to_a }
      assert_match(/urn collision/, error.message)
      assert_match(/differ/, error.message)
    end
  end

  # A real sync unpacks the corpus directory BESIDE __MACOSX junk; the
  # fixture dir carries CTH folders at its root. Both roots resolve, and
  # the junk sibling is never scanned.
  def test_corpus_root_resolves_the_real_zip_layout_and_ignores_macosx
    Dir.mktmpdir do |work|
      nested = File.join(work, CORPUS_DIR, "CTH 433_XML_BESRIT")
      FileUtils.mkdir_p(nested)
      FileUtils.cp(File.join(workdir, "CTH 433_XML_BESRIT/KBo 43.277.xml"), nested)
      decoy = File.join(work, "__MACOSX", CORPUS_DIR, "CTH 433_XML_BESRIT")
      FileUtils.mkdir_p(decoy)
      File.write(File.join(decoy, "._KBo 43.277.xml"), "AppleDouble junk")
      refs = adapter.discover(work).to_a
      assert_equal [DAMAGE_URN], refs.map(&:id)
      assert_includes refs.first.path, CORPUS_DIR
    end
  end

  # -- parse: quarantine honesty (the Beta reality) ---------------------------

  def test_parse_quarantines_the_malformed_upstream_shape
    assert_raises(Nabu::ParseError, "a malformed file must quarantine") do
      adapter.parse(quarantine_ref("KUB 10.7.xml", "urn:nabu:tlhdig:612:tlh:kub.10.7"))
    end
  end

  # The line-less stub (witness block + a <gap> description, no line, no
  # word) is upstream's placeholder grain: skipped BY RULE, never quarantined
  # (quarantine review 2026-11-13).
  def test_parse_skips_the_line_less_stub_by_rule
    error = assert_raises(Nabu::DocumentSkipped) do
      adapter.parse(quarantine_ref("304_e.xml", "urn:nabu:tlhdig:222:tlh:304_e"))
    end
    refute_kind_of Nabu::ParseError, error
  end

  def test_parses_the_merged_manuscript_with_header_docid_and_facets
    document = adapter.parse(ref_for(MERGED_URN))
    assert_equal "hit", document.language
    assert_equal "KBo 52.195++ (CTH 626)", document.title
    assert_equal 32, document.count
    assert_equal "626", document.metadata.fetch("cth")
    assert_equal({ "value" => "hfr", "raw" => "HFR" }, document.metadata.dig("facets", "project"))
  end

  # P104-1 (the aggressive-mining law, owner-ruled 2026-09-26): the per-line lg tags were parsed since
  # P31-1 but never faceted — a mixed-language tablet (Hattic ritual
  # with Hittite rubrics, Akkadian beside Hittite) was invisible to any
  # language filter. One multi-valued "language" facet per document:
  # the distinct MAPPED line languages in attestation order ("und" and
  # inherit-empty lines never claim).
  def test_language_facet_carries_the_distinct_mapped_line_languages
    hurrian = adapter.parse(ref_for("urn:nabu:tlhdig:786:hfr:kbo.20.119"))
    assert_equal %w[hit xhu], hurrian.metadata.dig("facets", "language", "values").sort,
                 "the Hurrian-dominant tablet still claims its Hittite lines"
    bilingual = adapter.parse(ref_for("urn:nabu:tlhdig:314:tlh:kub.4.8"))
    assert_equal %w[akk hit], bilingual.metadata.dig("facets", "language", "values").sort
    monoglot = adapter.parse(ref_for(DAMAGE_URN))
    assert_equal ["hit"], monoglot.metadata.dig("facets", "language", "values")
  end

  # -- store: idempotent double-load ------------------------------------------

  def test_loads_idempotently_into_the_store
    db = store_test_db
    source = create_source(db)
    first = Nabu::Store::Loader.new(db: db, source: source).load_from(adapter, workdir: workdir)
    assert_equal 4, first.added
    assert_equal 0, first.errored
    assert_equal 167, db[:passages].count, "12 + 32 + 27 + 96 tablet lines"

    second = Nabu::Store::Loader.new(db: db, source: source).load_from(adapter, workdir: workdir)
    assert_equal 0, second.errored
    assert_equal 4, second.skipped, "a byte-identical reload skips every document"
    assert_equal 167, db[:passages].count
    assert_equal [1], db[:passages].distinct.select_map(:revision)
  end

  # -- the silver tier + the starling-piet seam, end to end -------------------

  def test_lemma_rows_index_as_silver_tier_for_the_disambiguated_subset_only
    db, fulltext = indexed_store
    rows = fulltext[Nabu::Store::Indexer::LEMMA_TABLE]
    refute_equal 0, rows.count, "the disambiguated subset mints lemma rows"
    assert_equal ["silver"], rows.select_map(:tier).uniq,
                 "every TLHdig lemma row carries the silver tier — never gold"
    refute rows.where(lemma_folded: "tarna").any?,
           "the unresolved multi-candidate tarn=a-/tarn=aḫḫ- word minted nothing"
  ensure
    fulltext&.disconnect
    db&.disconnect
  end

  def test_lemma_search_answers_the_citation_form_labeled_silver
    db, fulltext = indexed_store
    search = Nabu::Query::LemmaSearch.new(catalog: db, fulltext: fulltext)
    results = search.run("ḫūmant")
    assert_equal ["#{MERGED_URN}:9", "#{MERGED_URN}:17"], results.map(&:urn),
                 "both attestations (ḫumantuš ACC.PL + ḫumantaš D/L.PL, each digit-selected) " \
                 "answer the dictionary form — ḫ folds to h, the stem hyphen is off"
    assert_equal ["silver"], results.map(&:tier).uniq, "every hit is labeled"
    assert_empty search.run("ḫūmant", gold_only: true),
                 "--gold-only excludes the automatic layer wholesale"
  ensure
    fulltext&.disconnect
    db&.disconnect
  end

  # The measured seam: a starling-piet HITT reflex row (Hittite and
  # Tokharian reflexes are S. Starostin's own additions to piet) resolves
  # a SILVER count against TLHdig — and the gold count honestly stays nil.
  def test_a_piet_hitt_reflex_lights_a_silver_count_through_reflex_views
    db, fulltext = indexed_store
    entry_id = seed_reflex_entry(db, [["ḫūmant-", "hit"]])
    views = Nabu::Query::ReflexViews.new(catalog: db, fulltext: fulltext).for_entry(entry_id)
    view = views.find { |v| v.word == "ḫūmant-" } || flunk("ḫūmant- view missing")
    assert_nil view.attested_count, "no gold rows exist — the gold claim stays honestly absent"
    assert_equal 2, view.silver_count, "both TLHdig attestations answer, labeled silver"
  ensure
    fulltext&.disconnect
    db&.disconnect
  end

  # -- fetch (WebMock only, no network) ---------------------------------------

  def zip_body
    @zip_body ||= zip_body_for(CORPUS_DIR)
  end

  def zip_body_for(corpus_dir)
    Dir.mktmpdir do |dir|
      corpus = File.join(dir, corpus_dir)
      Dir.glob(File.join(workdir, "CTH *")).each do |folder|
        FileUtils.mkdir_p(File.join(corpus, File.basename(folder)))
        FileUtils.cp_r(Dir.glob(File.join(folder, "*")), File.join(corpus, File.basename(folder)))
      end
      FileUtils.mkdir_p(File.join(dir, "__MACOSX", corpus_dir))
      File.write(File.join(dir, "__MACOSX", corpus_dir, "._junk"), "AppleDouble junk")
      zip = File.join(dir, "corpus.zip")
      Dir.chdir(dir) { Nabu::Shell.run("zip", "-q", "-r", zip, corpus_dir, "__MACOSX") }
      File.binread(zip)
    end
  end

  def stub_zenodo(body)
    stub_request(:get, Nabu::Adapters::Tlhdig::ZIP_URL)
      .to_return(status: 200, body: body,
                 headers: { "Last-Modified" => "Thu, 21 May 2026 00:00:00 GMT" })
  end

  def test_fetch_pins_the_zip_sha_and_unpacks_the_corpus_beside_the_junk
    body = zip_body
    stub_zenodo(body)
    Dir.mktmpdir do |work|
      report = Nabu::Adapters::Tlhdig.new(pin: Digest::SHA256.hexdigest(body)).fetch(work)
      assert_instance_of Nabu::FetchReport, report
      assert_equal Digest::SHA256.hexdigest(body), report.sha
      assert File.directory?(File.join(work, "__MACOSX")),
             "the artifact lands whole — junk exclusion is a discovery rule, not a fetch mutilation"
      assert_equal ALL_URNS, adapter.discover(work).to_a.map(&:id)
    end
  end

  # The Beta 0.3 → 0.4 re-pin renames the corpus directory: every held
  # path is doomed, so the withdrawal breaker trips unless forced; forced,
  # the old tree goes to the attic and discover reads the new one alone.
  def test_a_re_pin_renaming_the_corpus_directory_trips_the_breaker_then_attics_the_old_tree
    old_body = zip_body_for("TLHbasisONLINE25_1_ZENODO_Beta_03")
    new_body = zip_body_for("TLHbasisONLINE25_1_ZENODO_Beta_04")
    Dir.mktmpdir do |work|
      stub_zenodo(old_body)
      Nabu::Adapters::Tlhdig.new(pin: Digest::SHA256.hexdigest(old_body)).fetch(work)
      stub_request(:get, Nabu::Adapters::Tlhdig::ZIP_URL)
        .to_return(status: 200, body: new_body,
                   headers: { "Last-Modified" => "Thu, 19 Nov 2026 00:00:00 GMT" })
      repin = Nabu::Adapters::Tlhdig.new(pin: Digest::SHA256.hexdigest(new_body))

      assert_raises(Nabu::SyncAborted) { repin.fetch(work) }
      assert(adapter.discover(work).all? { |ref| ref.path.include?("_Beta_03/") },
             "an aborted re-pin leaves the held tree in place")

      repin.fetch(work, force: true)
      refs = adapter.discover(work).to_a
      assert_equal ALL_URNS, refs.map(&:id), "identity is the CTH layout, not the corpus directory"
      assert(refs.all? { |ref| ref.path.include?("_Beta_04/") })
      assert_empty Dir.glob(File.join(work, "TLHbasisONLINE25_1_ZENODO_Beta_03", "**", "*.xml")),
                   "the old files left the live root (their empty folder skeleton stays, passed over)"
      refute_empty Dir.glob(File.join(work, Nabu::Adapter::ATTIC_DIRNAME, "**", "*.xml")),
                   "the old tree is atticked, never deleted"
    end
  end

  def test_two_corpus_directories_holding_manuscripts_are_ambiguous
    Dir.mktmpdir do |work|
      %w[TLHbasisONLINE25_1_ZENODO_Beta_03 TLHbasisONLINE25_1_ZENODO_Beta_04].each do |name|
        FileUtils.mkdir_p(File.join(work, name))
        FileUtils.cp_r(File.join(workdir, "CTH 314_XML_TLH"), File.join(work, name))
      end
      error = assert_raises(Nabu::ParseError) { adapter.discover(work).to_a }
      assert_match(/one corpus directory expected/, error.message)
    end
  end

  def test_fetch_refuses_a_body_that_misses_the_pin
    body = zip_body
    stub_zenodo(body)
    Dir.mktmpdir do |work|
      error = assert_raises(Nabu::FetchError) { adapter.fetch(work) }
      assert_match(/sha256/, error.message)
      assert_match(/#{Nabu::Adapters::Tlhdig::ZIP_SHA256[0, 12]}/, error.message)
      assert_empty adapter.discover(work).to_a, "a refused fetch leaves the tree untouched"
    end
  end

  def test_fetch_wraps_http_failures_as_fetch_errors
    stub_request(:get, Nabu::Adapters::Tlhdig::ZIP_URL).to_return(status: 503)
    Dir.mktmpdir do |work|
      assert_raises(Nabu::FetchError) { adapter.fetch(work) }
    end
  end

  private

  def ref_for(urn)
    adapter.discover(workdir).to_a.find { |ref| ref.id == urn } || flunk("no ref #{urn}")
  end

  def quarantine_ref(file, urn)
    Nabu::DocumentRef.new(
      source_id: "tlhdig", id: urn,
      path: File.join(workdir, "quarantine", file),
      metadata: { "cth" => "999", "project" => "TLH" }
    )
  end

  def fixture_bytes(relative)
    File.binread(File.join(workdir, relative))
  end

  def seed_twin(work, second:)
    twin = fixture_bytes("CTH 433_XML_BESRIT/KBo 43.277.xml")
    %w[BESRIT TLH].zip([twin, second]).each do |bin, bytes|
      dir = File.join(work, "CTH 999_XML_TLH", bin)
      FileUtils.mkdir_p(dir)
      File.binwrite(File.join(dir, "KUB 46.39+.xml"), bytes)
    end
  end

  def create_source(_db)
    Nabu::Store::Source.create(
      slug: "tlhdig", name: "TLHdig", adapter_class: "Nabu::Adapters::Tlhdig",
      license_class: "attribution"
    )
  end

  # Load the fixtures and index EXACTLY as sync/rebuild do for a source
  # the registry declares silver (the P26-0 wire format).
  def indexed_store
    db = store_test_db
    source = create_source(db)
    Nabu::Store::Loader.new(db: db, source: source).load_from(adapter, workdir: workdir)
    fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
    Nabu::Store::Indexer.rebuild!(catalog: db, fulltext: fulltext,
                                  lemma_tiers: { "tlhdig" => "silver" })
    [db, fulltext]
  end

  # A dictionary entry with reflex rows folded the starling way (member
  # fold: parens + trailing stem hyphen off before the language fold) —
  # the same word_folded the real piet shelf mints for its HITT column.
  def seed_reflex_entry(db, words)
    recon = Nabu::Store::Source.create(
      slug: "recon", name: "Recon", adapter_class: "TestAdapter", license_class: "attribution"
    )
    dictionary = Nabu::Store::Dictionary.create(
      source_id: recon.id, slug: "recon-piet", title: "PIE etymology", language: "ine-pro"
    )
    entry = Nabu::Store::DictionaryEntry.create(
      dictionary_id: dictionary.id, urn: "urn:nabu:dict:recon-piet:test", entry_id: "test",
      key_raw: "*test-", headword: "*test-", headword_folded: "test", body: "b",
      content_sha256: "x"
    )
    words.each_with_index do |(word, language), seq|
      folded = Nabu::Normalize.search_form(word.delete("()⁽⁾").sub(/-\z/, ""), language: language)
      db[:dictionary_reflexes].insert(
        dictionary_entry_id: entry.id, seq: seq, lang_code: "HITT", language: language,
        word: word, word_folded: folded
      )
    end
    entry.id
  end
end
