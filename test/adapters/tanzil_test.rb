# frozen_string_literal: true

require "test_helper"
require "digest"
require "fileutils"
require "tmpdir"

# Nabu::Adapters::Tanzil — the Tanzil Quran Text (Uthmani, version 1.1) as
# one document per sura, one passage per verse, the verse text stored
# BYTE-VERBATIM (the per-source NFC exemption, owner ruling 2026-11-28: the
# licence forbids any change). Includes the shared AdapterConformance suite
# against the trimmed real file (the copyright block verbatim, suras 1, 97
# and 112 whole). No network: fetch runs against WebMock.
class TanzilTest < Minitest::Test
  include AdapterConformance
  include StoreTestDB

  ADAPTER = Nabu::Adapters::Tanzil
  FIXTURES = Nabu::TestSupport.fixtures("tanzil")
  FILE = File.join(FIXTURES, "quran-uthmani.xml")
  URL = "https://tanzil.net/pub/download/index.php?quranType=uthmani&outType=xml&agree=true"
  URNS = %w[urn:nabu:tanzil:1 urn:nabu:tanzil:97 urn:nabu:tanzil:112].freeze

  def conformance_adapter = ADAPTER.new

  def conformance_workdir = FIXTURES

  def conformance_expected_source_id = "tanzil"

  def adapter = ADAPTER.new

  def document(urn)
    a = adapter
    a.parse(a.discover(FIXTURES).find { |ref| ref.id == urn })
  end

  def verse(urn) = document(urn.sub(/:\d+\z/, "")).find { |p| p.urn == urn }

  # Every aya's text attribute exactly as the file's bytes carry it, keyed
  # "sura:aya" — read with a byte regex, never through the XML parser, so
  # the comparison is against upstream's own bytes.
  def upstream_bytes
    @upstream_bytes ||= begin
      sura = nil
      File.binread(FILE).each_line.with_object({}) do |line, out|
        sura = line[/<sura index="(\d+)"/n, 1] || sura
        aya, text = line.match(/<aya index="(\d+)" text="([^"]*)"/n)&.captures
        out["#{sura}:#{aya}"] = text if aya
      end
    end
  end

  # --- manifest ---------------------------------------------------------------

  def test_manifest_records_the_header_terms_verbatim
    manifest = ADAPTER.manifest
    assert_equal "tanzil", manifest.id
    assert_equal "attribution", manifest.license_class
    assert_includes manifest.license, "License: Creative Commons Attribution 3.0"
    assert_includes manifest.license, "Permission is granted to copy and distribute verbatim copies " \
                                      "of this text, but CHANGING IT IS NOT ALLOWED."
    assert_includes manifest.license, "This copyright notice shall be included in all verbatim copies"
    assert_includes manifest.credit, "Tanzil Project"
    assert_includes manifest.credit, "https://tanzil.net"
    assert_equal "https://tanzil.net", manifest.upstream_url
    assert_equal "tanzil-xml", manifest.parser_family
    assert_equal URL, ADAPTER::FILE_URL
  end

  def test_nothing_is_materialized_beside_the_fetched_file
    assert_empty ADAPTER.materialized_paths
  end

  def test_the_source_is_on_the_per_source_nfc_exemption_list
    assert Nabu::Normalize.nfc_exempt_source?(ADAPTER.manifest.id)
    refute Nabu::Normalize.nfc_exempt?(ADAPTER::LANGUAGE), "Arabic is not a language exemption"
  end

  # --- discover ---------------------------------------------------------------

  def test_discover_mints_one_ref_per_sura
    refs = adapter.discover(FIXTURES).to_a
    assert_equal URNS, refs.map(&:id)
    assert(refs.all? { |ref| ref.source_id == "tanzil" && ref.path == File.expand_path(FILE) })
    assert_equal([1, 97, 112], refs.map { |ref| ref.metadata.fetch("sura") })
  end

  def test_discover_of_an_unfetched_workdir_yields_nothing
    Dir.mktmpdir { |dir| assert_empty adapter.discover(dir).to_a }
  end

  def test_a_file_without_the_copyright_notice_is_a_loud_parse_error
    Dir.mktmpdir do |dir|
      bytes = File.binread(FILE)
      File.binwrite(File.join(dir, ADAPTER::FILENAME), bytes.sub(/<!--.*?-->/m, ""))
      error = assert_raises(Nabu::ParseError) { adapter.discover(dir).to_a }
      assert_match(/copyright notice/, error.message)
    end
  end

  def test_the_fixture_tree_holds_no_skips_and_a_stray_file_is_unrecognized
    skips = adapter.discovery_skips(FIXTURES)
    assert_equal [0, 0], [skips.skipped_by_rule, skips.unrecognized], "README/manifest are fixture furniture"
    Dir.mktmpdir do |dir|
      FileUtils.cp(FILE, dir)
      File.write(File.join(dir, Nabu::FileFetch::STATE_FILE), "{}")
      File.write(File.join(dir, "quran-simple.xml"), "<quran/>")
      skips = adapter.discovery_skips(dir)
      assert_equal 0, skips.skipped_by_rule
      assert_equal 1, skips.unrecognized, "the FileFetch state file is bookkeeping, never counted"
      assert(skips.notes.any? { |note| note.include?("quran-simple.xml") })
    end
  end

  # --- parse ------------------------------------------------------------------

  def test_a_sura_document_is_titled_and_carries_its_metadata
    doc = document("urn:nabu:tanzil:1")
    assert_equal "ara", doc.language
    assert_equal "Sura 1 — Al-Faatiha (The Opening)", doc.title
    assert_equal({ "sura" => 1, "work" => "Quran", "sura_name" => "Al-Faatiha", "sura_name_en" => "The Opening",
                   "sura_name_ar" => "الفاتحة", "revelation_type" => "Meccan" }, doc.metadata)
    assert_equal "Sura 97 — Al-Qadr (The Power, Fate)", document("urn:nabu:tanzil:97").title
  end

  def test_passages_are_the_verses_cited_by_verse_number
    assert_equal (1..7).map { |n| "urn:nabu:tanzil:1:#{n}" }, document("urn:nabu:tanzil:1").map(&:urn)
    assert_equal 5, document("urn:nabu:tanzil:97").size
    assert_equal 4, document("urn:nabu:tanzil:112").size
  end

  # The licence forbids any change: every stored verse is upstream's bytes,
  # exactly — no NFC, no mark trimming, no whitespace cleanup.
  def test_every_stored_verse_is_byte_identical_to_upstream
    URNS.each do |doc_urn|
      document(doc_urn).each do |passage|
        citation = passage.urn.delete_prefix("urn:nabu:tanzil:")
        assert_equal upstream_bytes.fetch(citation), passage.text.b, passage.urn
      end
    end
    assert_equal 16, upstream_bytes.size
  end

  # The regression pin (the offending bytes): Q 112:1 as Tanzil ships it
  # writes shadda U+0651 BEFORE fatha U+064E in ٱللَّهُ — NFC swaps them
  # (ccc 33 vs 30), so a normalized store would rewrite the text.
  def test_a_verse_nfc_would_change_is_stored_unnormalized
    text = verse("urn:nabu:tanzil:112:1").text
    pinned = "قُلْ هُوَ ٱللَّهُ " \
             "أَحَدٌ"
    assert_equal pinned, text
    assert_equal upstream_bytes.fetch("112:1"), text.b
    refute_equal text, text.unicode_normalize(:nfc), "NFC would alter this verse"
    refute text.unicode_normalized?(:nfc)
  end

  # 15 of the 16 fixture verses carry a mark order NFC would rewrite (the
  # whole file: 5,748 of 6,236); 112:3 has no shadda and is NFC-stable.
  def test_most_fixture_verses_are_not_nfc_stable
    stable = URNS.flat_map { |urn| document(urn).select { |p| p.text == p.text.unicode_normalize(:nfc) } }
    assert_equal ["urn:nabu:tanzil:112:3"], stable.map(&:urn)
  end

  def test_the_bismillah_rides_the_first_verse_verbatim
    q97 = verse("urn:nabu:tanzil:97:1").annotations.fetch("bismillah")
    assert q97.start_with?("بِّ"), "sura 97's basmala carries its own shadda on the ba"
    assert_includes verse("urn:nabu:tanzil:112:1").annotations.keys, "bismillah"
    assert_empty verse("urn:nabu:tanzil:1:1").annotations, "in sura 1 the basmala IS verse 1"
    assert_empty verse("urn:nabu:tanzil:112:2").annotations
    raw = File.binread(FILE)[/<aya index="1" text="[^"]*" bismillah="([^"]*)"/n, 1]
    assert_equal raw, q97.b
  end

  # Findability: the search form folds through NFC + mark strip, so the
  # verbatim verse indexes exactly as the Cairo text and the Quranic Arabic
  # Corpus (keyed to this very text) index the same citations.
  def test_the_search_form_matches_the_sibling_quran_texts
    assert_equal "قل هو الله احد", verse("urn:nabu:tanzil:112:1").text_normalized
    assert_equal "بسم الله الرحمن الرحيم", verse("urn:nabu:tanzil:1:1").text_normalized
    qac = Nabu::Adapters::QuranicCorpus.new
    qac_dir = Nabu::TestSupport.fixtures("quranic-corpus")
    qac_passages = qac.discover(qac_dir).flat_map { |ref| qac.parse(ref).to_a }
    qac_forms = qac_passages.to_h { |p| [p.urn.delete_prefix("urn:nabu:quranic-corpus:"), p.text_normalized] }
    %w[1:1 1:2 1:5 1:7 112:1 112:2 112:3 112:4].each do |citation|
      assert_equal qac_forms.fetch(citation), verse("urn:nabu:tanzil:#{citation}").text_normalized, "Q #{citation}"
    end
  end

  def test_a_bare_letter_query_finds_the_verbatim_verse_through_search
    catalog = store_test_db
    fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
    source = Nabu::Store::Source.create(slug: "tanzil", name: "Tanzil", adapter_class: ADAPTER.name,
                                        license_class: "attribution")
    Nabu::Store::Loader.new(db: catalog, source: source).load_from(conformance_adapter, workdir: FIXTURES, full: true)
    Nabu::Store::Indexer.rebuild!(catalog: catalog, fulltext: fulltext)
    stored = catalog[:passages].where(urn: "urn:nabu:tanzil:112:1").first
    assert_equal upstream_bytes.fetch("112:1"), stored[:text].b, "the store is byte-transparent"
    hits = Nabu::Query::Search.new(catalog: catalog, fulltext: fulltext).run("الصمد")
    assert_includes hits.map(&:urn), "urn:nabu:tanzil:112:2"
  ensure
    fulltext&.disconnect
  end

  def test_a_sura_short_of_its_verse_count_is_a_parse_error
    Dir.mktmpdir do |dir|
      bytes = File.binread(FILE).lines.reject { |l| l.include?('<aya index="4" text="وَلَمْ'.b) }.join
      File.binwrite(File.join(dir, ADAPTER::FILENAME), bytes)
      a = adapter
      ref = a.discover(dir).find { |r| r.id.end_with?(":112") }
      error = assert_raises(Nabu::ParseError) { a.parse(ref) }
      assert_match(/sura 112: verses 1\.\.3, expected 1\.\.4/, error.message)
    end
  end

  # --- dating: the ruled per-work era ------------------------------------------

  def test_the_timeline_reads_the_work_era_row
    assert_equal :work_era, Nabu::Store::TimelineBuilder::MetadataDates::SHAPES.fetch("tanzil")
    eras = Nabu::WorkEras.default
    assert_equal "work", eras.key_for("tanzil")
    assert_equal [610, 632], eras.lookup("tanzil", "Quran").band
  end

  # --- registry ----------------------------------------------------------------

  def test_registry_row_is_registered_wired_and_manual
    entry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))["tanzil"]
    refute_nil entry, "config/sources/ must register tanzil"
    assert_equal ADAPTER, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-11-28"
    assert_equal "manual", entry.sync_policy
    assert_equal ["arabic"], entry.axes
  end

  def test_probe_targets_the_one_download
    targets = ADAPTER.http_probe_targets
    assert_equal 1, targets.size
    assert_equal URL, targets.first.zip_url
    assert_equal Nabu::FileFetch::STATE_FILE, targets.first.state_file
  end

  # --- fetch (WebMock only) ---------------------------------------------------

  def body = @body ||= File.binread(FILE)

  def body_sha(bytes) = Digest::SHA256.hexdigest(bytes.byteslice(bytes.index("<quran>")..))

  def test_fetch_lands_the_file_byte_for_byte_and_verifies_the_text_pin
    stub_request(:get, URL).to_return(status: 200, body: body)
    Dir.mktmpdir do |dir|
      report = ADAPTER.new(text_sha256: body_sha(body)).fetch(dir)
      assert_equal body, File.binread(File.join(dir, ADAPTER::FILENAME)), "the notice stays with the text"
      assert_equal Digest::SHA256.hexdigest(body), report.sha
    end
  end

  # The header's copyright year is generated ("2007-2026" on the day of
  # download), so the pin covers the text — the <quran> element onward —
  # and a new year in the notice is not drift.
  def test_a_new_copyright_year_in_the_header_is_not_drift
    next_year = body.sub("Copyright (C) 2007-2026", "Copyright (C) 2007-2027")
    refute_equal body, next_year
    stub_request(:get, URL).to_return(status: 200, body: next_year)
    Dir.mktmpdir do |dir|
      ADAPTER.new(text_sha256: body_sha(body)).fetch(dir)
      assert_equal next_year, File.binread(File.join(dir, ADAPTER::FILENAME))
    end
  end

  def test_fetch_refuses_a_changed_text_with_the_tree_untouched
    stub_request(:get, URL).to_return(status: 200, body: body)
    Dir.mktmpdir do |dir|
      error = assert_raises(Nabu::FetchError) { ADAPTER.new.fetch(dir) }
      assert_match(/text sha256.*review upstream/, error.message)
      refute File.exist?(File.join(dir, ADAPTER::FILENAME))
    end
  end

  def test_fetch_refuses_a_notice_without_the_licence_terms
    altered = body.sub("CHANGING IT IS NOT ALLOWED", "CHANGES ARE WELCOME")
    stub_request(:get, URL).to_return(status: 200, body: altered)
    Dir.mktmpdir do |dir|
      error = assert_raises(Nabu::FetchError) { ADAPTER.new(text_sha256: body_sha(altered)).fetch(dir) }
      assert_match(/copyright notice/, error.message)
      refute File.exist?(File.join(dir, ADAPTER::FILENAME))
    end
  end

  def test_the_pin_and_the_census_are_the_fixture_readmes
    readme = File.read(File.join(FIXTURES, "README.md"))
    assert_includes readme, ADAPTER::TEXT_SHA256
    %w[6,236 5,748 114].each { |figure| assert_includes readme, figure }
  end
end
