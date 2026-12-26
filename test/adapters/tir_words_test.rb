# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# The tir-words adapter: the Word and Morpheme pages of the Thesaurus
# Inscriptionum Raeticarum as the Raetic dictionary shelf. Dictionary-
# shaped, so it mirrors the conformance checks for the dictionary shape
# (manifest validity, discover→parse round-trip, id uniqueness/stability,
# NFC, license class) beside the DictionaryLoader idempotency contract.
# Fixtures = real api.php page envelopes, 2026-12-26.
class TirWordsTest < Minitest::Test
  include StoreTestDB

  FIXTURES = Nabu::TestSupport.fixtures("tir-words")

  def adapter = Nabu::Adapters::TirWords.new(delay: 0)

  def entry_for(title)
    ref = adapter.discover(FIXTURES).find { |candidate| candidate.id == "tir-words:#{title}" }
    refute_nil ref, title
    adapter.parse(ref).first
  end

  # --- manifest (the conformance mirror) ------------------------------------

  def test_manifest_is_valid_and_holds_the_tir_nc_posture
    manifest = adapter.manifest
    assert_kind_of Nabu::SourceManifest, manifest
    assert_equal "tir-words", manifest.id
    assert_includes Nabu::SourceManifest::LICENSE_CLASSES, manifest.license_class
    assert_equal "nc", manifest.license_class
    assert_equal Nabu::Adapters::Tir::MANIFEST.license, manifest.license,
                 "one wiki, one license posture — the quote is shared verbatim"
    assert_equal "wiki-template", manifest.parser_family
    assert_equal "https://tir.univie.ac.at", manifest.upstream_url
  end

  def test_content_kind_is_dictionary_with_the_raetic_cover_language
    assert_equal :dictionary, Nabu::Adapters::TirWords.content_kind
    assert_equal "xrr", Nabu::Adapters::TirWords::LANGUAGE
  end

  # --- discover → parse round-trip ------------------------------------------

  def test_discover_yields_one_ref_per_word_and_morpheme_page_with_stable_ids
    refs = adapter.discover(FIXTURES).to_a
    assert_equal [")le", "-ke", "esimnesi", "φelna"].map { |t| "tir-words:#{t}" }, refs.map(&:id)
    refs.each { |ref| assert_equal "tir-words", ref.source_id }
    assert_equal refs.map(&:id), adapter.discover(FIXTURES).map(&:id)
    assert_equal refs.size, refs.map(&:id).uniq.size
  end

  def test_parse_yields_one_nfc_entry_per_page
    adapter.discover(FIXTURES).each do |ref|
      document = adapter.parse(ref)
      assert_kind_of Nabu::DictionaryDocument, document
      assert_equal "tir-words", document.slug
      assert_equal 1, document.size
      document.each do |entry|
        assert entry.headword.unicode_normalized?(:nfc)
        assert entry.body.unicode_normalized?(:nfc)
        refute_empty entry.body
      end
    end
  end

  # The wiki's "unknown" hub page (Category:Word, no {{word}} block) is the
  # rejected grain: skipped by rule at discover, counted with its note.
  def test_the_unknown_hub_page_is_skipped_by_rule
    refute(adapter.discover(FIXTURES).any? { |ref| ref.id == "tir-words:unknown" })
    skips = adapter.discovery_skips(FIXTURES)
    assert_equal 1, skips.skipped_by_rule
    assert_match(%r{pages/Word/unknown\.json: skipped by rule — no \{\{word\}\} block}, skips.notes.first)
  end

  # --- the entry shape --------------------------------------------------------

  def test_esimnesi_carries_grammar_lemma_gloss_and_the_attestation_tables
    entry = entry_for("esimnesi")
    assert_equal "xrr", entry.language
    assert_equal "of/by Esimne", entry.gloss
    assert_includes entry.body, "proper noun · singular · pertinentive · masculine"
    assert_includes entry.body, "Lemma: esimn-"
    assert_includes entry.body, "Morphemic analysis: esimne-si"
    assert_includes entry.body, "ST-3 · esimnesi", "a table row reads as one line"
    assert_includes entry.body, "AE 1935, 103 · SURIUS ESSIMNI F(ILIUS)"
    refute_includes entry.body, "index::"
    refute_includes entry.body, "{|"
  end

  def test_a_greek_letter_headword_folds_and_keeps_the_editorial_note_out
    entry = entry_for("φelna")
    assert_equal "φelna", entry.headword
    assert_equal "Φelna", entry.gloss
    refute_empty entry.headword_folded
    refute_includes entry.body, "andere φel-Namen", "the editors' internal problem note is not content"
  end

  def test_a_fragment_title_stays_verbatim
    entry = entry_for(")le")
    assert_equal ")le", entry.headword
    assert_equal "by/of ?", entry.gloss
    assert_includes entry.body, "pertinentive suffix -le"
  end

  def test_a_morpheme_page_takes_the_first_named_language_and_glosses_by_function
    entry = entry_for("-ke")
    assert_equal "xrr", entry.language, "\"Raetic, Etruscan\" — the first named language is the entry's"
    assert_equal "preterite active", entry.gloss
    assert_includes entry.body, "inflectional morpheme · function: preterite active"
    assert_includes entry.body, "Language: Raetic, Etruscan"
    assert_includes entry.body, "Phonemic analysis: /ke/"
  end

  # --- DictionaryLoader contract --------------------------------------------

  def test_loading_the_fixture_twice_is_idempotent_with_stable_urns
    db = store_test_db
    source = Nabu::Store::Source.create(
      slug: "tir-words", name: "TIR words", adapter_class: "Nabu::Adapters::TirWords",
      license: "nc", license_class: "nc", upstream_url: "https://tir.univie.ac.at", enabled: false
    )
    loader = Nabu::Store::DictionaryLoader.new(db: db, source: source)
    first = loader.load_from(adapter, workdir: FIXTURES)
    assert_equal 4, first.added
    assert_equal 0, first.errored
    second = loader.load_from(adapter, workdir: FIXTURES)
    assert_equal 0, second.added
    assert_equal 4, second.skipped
    assert_equal [1], db[:dictionary_entries].select_map(:revision).uniq
    assert_equal "urn:nabu:dict:tir-words:esimnesi", db[:dictionary_entries].where(entry_id: "esimnesi").get(:urn)
  end

  # --- fetch (WebMock; the TIR api, Word and Morpheme only) -------------------

  def test_fetch_crawls_the_tir_word_and_morpheme_categories
    api = "https://tir.univie.ac.at/api.php"
    stub_request(:get, api)
      .with(query: hash_including("generator" => "categorymembers"))
      .to_return(status: 200, body: JSON.generate(
        { "query" => { "pages" => { "1" => { "pageid" => 1, "ns" => 0, "title" => "tite", "lastrevid" => 7 } } } }
      ))
    stub_request(:get, api)
      .with(query: hash_including("prop" => "revisions"))
      .to_return(status: 200, body: JSON.generate(
        { "query" => { "pages" => { "1" => {
          "pageid" => 1, "ns" => 0, "title" => "tite",
          "revisions" => [{ "revid" => 7, "timestamp" => "2026-12-26T00:00:00Z",
                            "slots" => { "main" => { "*" => "{{word\n|meaning='Tite'\n}}" } } }]
        } } } }
      ))

    Dir.mktmpdir do |dir|
      adapter.fetch(dir)
      assert File.file?(File.join(dir, "pages", "Word", "tite.json"))
      assert_requested :get, api, query: hash_including("gcmtitle" => "Category:Word"), times: 1
      assert_requested :get, api, query: hash_including("gcmtitle" => "Category:Morpheme"), times: 1
      assert_not_requested :get, api, query: hash_including("gcmtitle" => "Category:Inscription")
    end
  end

  # --- registry --------------------------------------------------------------

  def test_registry_row_is_unwired_manual_and_shares_the_tir_desks
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["tir-words"]
    refute_nil entry
    assert_equal Nabu::Adapters::TirWords, entry.adapter_class
    refute entry.wired, "wired: false until the first real sync is verified"
    assert_equal "manual", entry.sync_policy
    assert_equal registry["tir"].axes, entry.axes, "the two grains of one wiki share their desks"
  end
end
