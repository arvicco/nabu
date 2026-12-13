# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# Bartholomae's Altiranisches Wörterbuch in the Corpus Avesticum
# Berolinense edition (CC BY-NC-SA 4.0 → class nc). Dictionary-shaped, so
# — the CalfaLexiconTest stance — it mirrors AdapterConformance for the
# dictionary shape (manifest validity, discover→parse round-trip, id
# uniqueness and stability, NFC, license class) and adds the
# DictionaryLoader contract, the FileFetch path and the source-specific
# pins. Trimmed-real fixture: the page with its data array cut to 8
# articles (README).
class BartholomaeTest < Minitest::Test
  include StoreTestDB

  FIXTURES = Nabu::TestSupport.fixtures("bartholomae")
  URL = "https://cab.geschkult.fu-berlin.de/dictionaries/Bartholomae_Dictionary.html"
  IDS = %w[11-1 18-3 21-1 21-2 39-2 58-9 293-1 293-2].freeze

  def adapter = Nabu::Adapters::Bartholomae.new

  def document
    @document ||= adapter.parse(adapter.discover(FIXTURES).first)
  end

  def entry(id) = document.entries.find { |e| e.entry_id == id } || flunk("no entry #{id}")

  # --- manifest ---------------------------------------------------------------

  def test_manifest_records_the_nc_notice_verbatim
    manifest = Nabu::Adapters::Bartholomae.manifest
    assert_kind_of Nabu::SourceManifest, manifest
    assert_equal "bartholomae", manifest.id
    assert_equal "nc", manifest.license_class
    assert_includes manifest.license, "Corpus Avesticum Berolinense © 2018 by Alberto Cantera is licensed " \
                                      "under Creative Commons Attribution-NonCommercial-ShareAlike 4.0 " \
                                      "International"
    assert_equal URL, manifest.upstream_url
    assert_equal "aiw-json", manifest.parser_family
    assert_match(/Bartholomae/, manifest.credit)
    assert_equal :dictionary, Nabu::Adapters::Bartholomae.content_kind
  end

  # --- discover → parse -------------------------------------------------------

  def test_discover_yields_the_one_page_and_nothing_before_a_fetch
    refs = adapter.discover(FIXTURES).to_a
    assert_equal ["bartholomae:Bartholomae_Dictionary.html"], refs.map(&:id)
    assert_equal "bartholomae", refs.first.source_id
    Dir.mktmpdir { |empty| assert_empty adapter.discover(empty).to_a }
  end

  def test_parse_yields_one_dictionary_document_in_page_order
    assert_kind_of Nabu::DictionaryDocument, document
    assert_equal "bartholomae", document.slug
    assert_equal "ave", document.language
    assert_equal IDS, document.map(&:entry_id)
  end

  def test_entry_ids_are_unique_and_stable_across_independent_passes
    snapshot = lambda do
      fresh = adapter
      fresh.parse(fresh.discover(FIXTURES).first).map { |e| [e.entry_id, e.body, e.annotations] }
    end
    first = snapshot.call
    assert_equal first.map(&:first).uniq, first.map(&:first)
    assert_equal first, snapshot.call
  end

  def test_entry_output_is_nfc_and_non_empty
    document.each do |e|
      assert e.headword.unicode_normalized?(:nfc)
      assert e.body.unicode_normalized?(:nfc)
      refute_empty e.body
      refute_match(/[<>]/, e.body, "the article HTML is flattened")
    end
  end

  # --- the article ------------------------------------------------------------

  def test_an_article_keeps_the_german_gloss_and_the_english_draft_apart
    lord = entry("293-1")
    assert_equal "•1236-293-1=74", lord.key_raw
    assert_equal "²ahura-", lord.headword
    assert_equal "ahura", lord.headword_folded, "homograph digit and stem hyphen leave the key"
    assert_equal "Herr, Machthaber, Fürst", lord.gloss
    assert_equal "lord; ruler; prince", lord.annotations.fetch("gloss_en")
    assert_equal "draft", lord.annotations.fetch("gloss_en_status")
    assert_equal "CAB-editorial", lord.annotations.fetch("gloss_en_source")
    assert_equal "English (CAB draft translation): lord; ruler; prince", lord.body.lines(chomp: true).last
    refute_includes lord.gloss, "lord"
  end

  def test_the_column_citation_and_cab_passage_links
    made = entry("293-2")
    assert_equal "293-294", made.annotations.fetch("aiw_pages")
    assert_equal "AirWb. 293–294", made.annotations.fetch("citation")
    assert_includes made.body.lines(chomp: true), "AirWb. 293–294"
    assert_includes made.body, "[CAB YtWahr2.1] Yt. 14. 1"
    assert_includes made.body, "[p. 294]", "the print's page break rides bracketed"
    assert_equal ["ahuraδāta-"], made.annotations.fetch("cab_glossary")
    assert_equal "j", made.annotations.fetch("aiw_language")
  end

  def test_old_persian_articles_carry_peo_and_the_rest_ave
    assert_equal "peo", entry("21-2").language
    assert_equal "ainaira-", entry("21-2").headword, "the footnote mark leaves the display headword"
    assert_equal %w[ave], (document.entries - [entry("21-2")]).map(&:language).uniq
  end

  def test_an_article_without_meaning_or_translation_stays_honest
    bare = entry("18-3")
    assert_nil bare.gloss
    refute bare.annotations.key?("gloss_en")
    refute_match(/English/, bare.body)
  end

  def test_the_lookup_key_drops_the_edition_marks
    parser = Nabu::Adapters::BartholomaeParser.new
    assert_equal "antar", parser.folded_key("a^n^tar", "peo")
    assert_equal "ahura.tkaesa", parser.folded_key("ahura.̰tkaēša-", "ave")
    assert_equal "aevo.gafya", parser.folded_key("⁺aēvō.gafya-", "ave")
  end

  def test_a_page_without_the_data_script_is_a_parse_error
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "Bartholomae_Dictionary.html"), "<html><body>moved</body></html>")
      assert_raises(Nabu::ParseError) { adapter.parse(adapter.discover(dir).first) }
    end
  end

  # --- DictionaryLoader contract ---------------------------------------------

  def test_loads_idempotently_and_define_finds_the_stem
    db = store_test_db
    source = Nabu::Store::Source.create(slug: "bartholomae", name: "Bartholomae",
                                        adapter_class: "Nabu::Adapters::Bartholomae", license_class: "nc")
    first = Nabu::Store::DictionaryLoader.new(db: db, source: source).load_from(adapter, workdir: FIXTURES)
    assert_equal 0, first.errored
    assert_equal 8, db[:dictionary_entries].count
    second = Nabu::Store::DictionaryLoader.new(db: db, source: source).load_from(adapter, workdir: FIXTURES)
    assert_equal 0, second.errored
    assert_equal 8, db[:dictionary_entries].count, "a byte-identical reload upserts, never duplicates"
    hits = Nabu::Query::Define.new(catalog: db, lila: nil, form_lemma: nil, verb_lemma: nil, lects: nil)
                              .run("ahura", limit: nil).map(&:urn)
    assert_equal ["urn:nabu:dict:bartholomae:293-1"], hits
  ensure
    db&.disconnect
  end

  # --- fetch (WebMock only) ---------------------------------------------------

  def test_fetch_downloads_the_page_with_a_sha256_pin
    body = File.binread(File.join(FIXTURES, "Bartholomae_Dictionary.html"))
    stub_request(:get, URL).to_return(status: 200, body: body,
                                      headers: { "Last-Modified" => "Tue, 01 Dec 2026 13:49:34 GMT" })
    Dir.mktmpdir do |workdir|
      report = adapter.fetch(workdir)
      assert_equal Digest::SHA256.hexdigest(body), report.sha
      state = JSON.parse(File.read(File.join(workdir, Nabu::FileFetch::STATE_FILE)))
      assert_equal report.sha, state.fetch("sha256")
      assert_equal IDS, adapter.parse(adapter.discover(workdir).first).map(&:entry_id)
    end
  end

  def test_probe_heads_the_page_against_the_pin
    targets = Nabu::Adapters::Bartholomae.http_probe_targets
    assert_equal [URL], targets.map(&:zip_url)
    assert_equal [Nabu::FileFetch::STATE_FILE], targets.map(&:state_file)
  end

  # --- registry ---------------------------------------------------------------

  def test_registry_row_waits_wired_with_manual_sync_policy
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    row = registry["bartholomae"]
    assert_equal Nabu::Adapters::Bartholomae, row.adapter_class
    assert row.wired, "wired after the verified first sync of 2026-12-13"
    assert_equal "manual", row.sync_policy
  end
end
