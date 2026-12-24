# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# Andrew Ollett's Prakrit Lexicons repository as two pra dictionary shelves:
# Bollée's Bṛhatkalpabhāṣya glossary through a tolerant reader of the
# half-converted file, and Trivikrama's dēśya words joined to their
# Dēśīnāmamālā references. Dictionary-shaped, so the passage conformance
# suite does not apply; its checks are mirrored for the dictionary shape.
class PrakritLexiconsTest < Minitest::Test
  include StoreTestDB

  FIXTURES = Nabu::TestSupport.fixtures("prakrit-lexicons")

  def adapter = Nabu::Adapters::PrakritLexicons.new

  def documents = adapter.discover(FIXTURES).to_h { |ref| [ref.metadata["dictionary"], adapter.parse(ref)] }

  def bollee = documents.fetch("bollee-bkbh")
  def trivikrama = documents.fetch("trivikrama-desya")

  # --- manifest, kind, registry -------------------------------------------------

  def test_manifest_quotes_the_readme_licence
    manifest = adapter.manifest
    assert_equal "prakrit-lexicons", manifest.id
    assert_includes manifest.license, "The texts are made available under a CC 4.0 BY-SA license"
    assert_equal "attribution", manifest.license_class
    assert_equal "https://github.com/aso2101/prakrit_lexicons", manifest.upstream_url
  end

  def test_content_kind_is_dictionary_and_probe_is_git
    assert_equal :dictionary, Nabu::Adapters::PrakritLexicons.content_kind
    assert_equal :git, Nabu::Adapters::PrakritLexicons.remote_probe_strategy
  end

  def test_registry_row_exists_unwired
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["prakrit-lexicons"] || flunk("config/sources/ must register prakrit-lexicons")
    assert_equal Nabu::Adapters::PrakritLexicons, entry.adapter_class
    refute entry.wired, "unwired until the first real sync is verified"
    assert_equal "manual", entry.sync_policy
  end

  # --- discover and the rejected grains ------------------------------------------

  def test_discover_yields_the_two_shelves
    refs = adapter.discover(FIXTURES).to_a
    assert_equal %w[bollee-bkbh:EditedGlossary-Brhatkalpabhasya.txt trivikrama-desya:trivikrama-words.txt],
                 refs.map(&:id)
    Dir.mktmpdir { |empty| assert_empty adapter.discover(empty).to_a }
  end

  def test_every_other_upstream_file_is_skipped_by_rule_with_its_reason
    skips = adapter.discovery_skips(FIXTURES)
    assert_equal 5, skips.skipped_by_rule
    assert_equal 0, skips.unrecognized
    notes = skips.notes.join("\n")
    assert_match(/Brhatkalpabhasya_Glossary_a\.csv: letter a only/, notes)
    assert_match(/Abbreviations-Brhatkalpabhasya\.txt: the glossary's apparatus/, notes)
    assert_match(/dēśīnāmamālā\.xml: .*held as prakrit-texts DēNāMā/, notes)
    assert_match(/pāiyalacchī\.txt: .*held as prakrit-texts PāiLaNā/, notes)
    assert_match(/trivikrama-overflow\.txt: the tatsama/, notes)
  end

  # --- Bollée: the tolerant reader ------------------------------------------------

  def test_bollee_reads_the_row_shaped_lines_and_counts_the_rest
    assert_equal "pra", bollee.language
    assert_equal 24, bollee.size
    census = adapter.census(FIXTURES).fetch("bollee-bkbh")
    assert_equal 24, census[:entries]
    # antaga (quoting broken), -āe (unconverted), ādiyaṇa (quoting broken),
    # "I  ts." (a root head), "%-i-" (LaTeX comment), IKKHA (unconverted)
    assert_equal [17, 22, 23, 24, 25, 26], census[:unread_lines]
  end

  def test_bollee_etymology_is_the_gloss_and_the_first_columns_are_labelled
    entry = bollee.find { |e| e.entry_id == "aïiddha" } || flunk("aïiddha missing")
    assert_equal "ati + iddha", entry.gloss, "the Sanskrit equivalent, its {\\em} decoded"
    assert_equal "Dictionaries: not in PSM\nEtymology: ati + iddha\nFurther: 2161 (cty: atidīpta)", entry.body
  end

  def test_bollee_see_cells_become_crossrefs
    entry = bollee.find { |e| e.entry_id == "aïṁchaï" } || flunk("aïṁchaï missing")
    assert_nil entry.gloss
    assert_equal ["aïcchaï"], entry.crossrefs.map(&:target)
    assert_equal "Cross-reference: see aïcchaï", entry.body
  end

  def test_bollee_homograph_superscripts_stay_in_the_id_only
    first = bollee.find { |e| e.entry_id == "¹āiṭṭha" } || flunk("¹āiṭṭha missing")
    second = bollee.find { |e| e.entry_id == "²āiṭṭha" } || flunk("²āiṭṭha missing")
    assert_equal %w[āiṭṭha āiṭṭha], [first.headword, second.headword]
    assert_equal %w[ādiṣṭa āviṣṭa], [first.gloss, second.gloss]
  end

  def test_bollee_repeated_lemmas_get_positional_ids
    assert_equal %w[vāha vāha:2 vāha:3], bollee.select { |e| e.headword == "vāha" }.map(&:entry_id)
    assert_equal %w[accha accha:2], bollee.select { |e| e.headword == "accha" }.map(&:entry_id)
  end

  def test_bollee_footnotes_decode_into_the_body
    entry = bollee.find { |e| e.entry_id == "āiṅkhiṇiyā" } || flunk("āiṅkhiṇiyā missing")
    assert_includes entry.body, "(note: Traditionally the karṇa-piśācikā"
    refute_includes entry.body, "\\em"
  end

  # --- Trivikrama ------------------------------------------------------------------

  def test_trivikrama_joins_words_to_their_dnm_references
    assert_equal 34, trivikrama.size
    entry = trivikrama.find { |e| e.entry_id == "1" } || flunk("serial 1 missing")
    assert_equal "jhāḍaṁ", entry.headword
    assert_equal "latādigahanam", entry.gloss
    assert_equal <<~BODY.strip, entry.body
      Trivikrama, Prākṛtānuśāsana 3.4.72, no. 1
      Sanskrit: latādigahanam
      Dēśīnāmamālā: DNM 3.57
      Variants: S rūḍhaṁ, T jhāḍā for jhāḍaṁ. S latādigamana for gahanam
    BODY
  end

  def test_trivikrama_keeps_vaidyas_462a_and_glossless_words
    extra = trivikrama.find { |e| e.entry_id == "462A" } || flunk("462A missing")
    assert_equal "pōilikaṁ", extra.headword
    bare = trivikrama.find { |e| e.entry_id == "462" } || flunk("462 missing")
    assert_nil bare.gloss
    assert_includes bare.body, "Dēśīnāmamālā: DNM 2.34 [kuṭī vastranibaddha dravyam]"
    refute_includes bare.body, "Variants:", "an empty variants cell omits its lane"
  end

  def test_trivikrama_two_field_sidecar_rows_carry_only_the_dnm_lane
    entry = trivikrama.find { |e| e.entry_id == "843" } || flunk("843 missing")
    assert_includes entry.body, "Dēśīnāmamālā: DNM 2.57 [kaṇṇōllī]"
    refute_includes entry.body, "Variants:"
    assert_empty adapter.census(FIXTURES).fetch("trivikrama-desya")[:unread_lines]
  end

  # --- conformance mirror: ids, NFC, loader idempotency, define --------------------

  def test_ids_are_unique_stable_and_output_is_nfc
    2.times.map { documents.transform_values { |doc| doc.map(&:entry_id) } }.then do |first, second|
      assert_equal first, second
      first.each_value { |ids| assert_equal ids.uniq, ids }
    end
    documents.each_value do |doc|
      doc.each do |entry|
        assert entry.headword.unicode_normalized?(:nfc)
        assert entry.body.unicode_normalized?(:nfc)
      end
    end
  end

  def loader_setup
    db = store_test_db
    source = Nabu::Store::Source.create(
      slug: "prakrit-lexicons", name: "Prakrit Lexicons", adapter_class: "Nabu::Adapters::PrakritLexicons",
      license: "CC BY-SA 4.0", license_class: "attribution",
      upstream_url: "https://github.com/aso2101/prakrit_lexicons", enabled: false
    )
    [db, Nabu::Store::DictionaryLoader.new(db: db, source: source)]
  end

  def test_loading_twice_is_idempotent_and_define_finds_a_desi_word
    db, loader = loader_setup
    first = loader.load_from(adapter, workdir: FIXTURES)
    assert_equal 58, first.added
    second = loader.load_from(adapter, workdir: FIXTURES)
    assert_equal 0, second.added
    assert_equal 58, db[:dictionary_entries].count

    results = Nabu::Query::Define.new(catalog: db, lila: nil).run("jhadam", lang: "pra")
    assert_equal ["urn:nabu:dict:trivikrama-desya:1"], results.map(&:urn)
  end
end
