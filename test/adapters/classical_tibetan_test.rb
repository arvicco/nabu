# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# Nabu::Adapters::ClassicalTibetan: tibetan-nlp/classical-tibetan-corpus —
# five Classical Tibetan texts in CoNLL-U (the four SOAS "Tibetan in
# Digital Communication" texts, hand-tagged 2012–2015, and Tāranātha's
# History of Buddhism in India, machine-tagged 2017–2020), each token
# carrying a LEMMA, UPOS + UD features converted from the SOAS tagset, and
# the hand-made verb-argument relations of "Lexicography in Motion". The
# old-tibetan mold: a thin composition of the shared ConlluParser, with
# the aligned English as -en sibling documents.
#
# THE SILVER LEMMA TIER: upstream assigns lemmas by lexicon lookup ("Use
# the word + part-of-speech as the key …" — archive/README.md); nothing
# says they were hand-checked. Registry `lemma_tier: silver`.
class ClassicalTibetanTest < Minitest::Test
  include AdapterConformance
  include StoreTestDB

  FIXTURES = File.join(Nabu::TestSupport.fixtures("classical-tibetan"), "tree")
  PREFIX = "urn:nabu:classical-tibetan:"

  BU_STON = "#{PREFIX}bu_ston".freeze
  MARPA = "#{PREFIX}marpa".freeze
  MDZANGS = "#{PREFIX}mdzangs_blun".freeze
  MILA = "#{PREFIX}mila".freeze
  TARANATHA = "#{PREFIX}taranatha".freeze

  def conformance_adapter = Nabu::Adapters::ClassicalTibetan.new(translations: true)

  def conformance_workdir = FIXTURES

  def conformance_expected_source_id = "classical-tibetan"

  def adapter = conformance_adapter

  def workdir = conformance_workdir

  # -- discover ---------------------------------------------------------------

  def test_discover_yields_five_texts_and_their_en_refs_sorted_by_urn
    ids = adapter.discover(workdir).to_a.map(&:id)
    assert_equal [BU_STON, "#{BU_STON}-en", MARPA, "#{MARPA}-en", MDZANGS, "#{MDZANGS}-en",
                  MILA, "#{MILA}-en", TARANATHA, "#{TARANATHA}-en"], ids
  end

  def test_without_the_translations_flag_only_the_five_originals_are_discovered
    ids = Nabu::Adapters::ClassicalTibetan.new.discover(workdir).to_a.map(&:id)
    assert_equal [BU_STON, MARPA, MDZANGS, MILA, TARANATHA], ids
  end

  def test_the_translated_renderings_never_become_tibetan_documents
    paths = adapter.discover(workdir).to_a.reject { |ref| ref.metadata["kind"] }.map(&:path)
    refute(paths.any? { |path| path.end_with?("-translated.conllu") },
           "the -translated files re-render the same tokens at page grain")
  end

  def test_rejected_grains_are_counted_by_rule
    skips = adapter.discovery_skips(workdir)
    # 2 -translated Tibetan renderings + 1 brat page + 3 lookup tables
    assert_equal 6, skips.skipped_by_rule
    assert_equal 0, skips.unrecognized
    assert(skips.notes.any? { |note| note.include?("brat") })
  end

  # -- parse: the xct originals ----------------------------------------------

  def test_bu_ston_parses_as_xct_with_stripped_citations
    document = adapter.parse(ref_for(BU_STON))
    assert_equal "xct", document.language
    assert_equal 4, document.count, "trimmed fixture: the real first 4 blocks"
    assert_equal "#{BU_STON}:001a:T1", document.first.urn
    assert document.first.text.start_with?("བདེ་བར་གཤེགས་པའི་བསྟན་བའི་")
  end

  def test_lemmas_features_and_relations_ride_the_tokens
    tokens = adapter.parse(ref_for(BU_STON)).first.annotations["tokens"]
    taught = tokens.find { |token| token["form"] == "བསྟན་བ" }
    assert_equal "སྟོན་", taught["lemma"], "the stem-lexicon lemma: future stem → citation verb"
    assert_equal "VERB", taught["upos"]
    assert_equal "Tense=Fut|VerbForm=Vnoun", taught["feats"]
    case_marker = tokens.find { |token| token["form"] == "ར་" }
    assert_equal "དུ་√case", case_marker["lemma"], "√-marked lemmas ride verbatim"

    relation = adapter.parse(ref_for(MARPA)).first.annotations["tokens"]
                      .find { |token| token["deprel"] == "arg1" }
    assert_equal "མཐོང་བ་", relation["form"]
    assert_equal "10", relation["head"], "the hand-made verb-argument edge"
  end

  def test_the_original_passages_carry_no_english
    refute_match(/harvest/, JSON.generate(adapter.parse(ref_for(MILA)).map(&:annotations)),
                 "text_en belongs to the -en sibling")
  end

  def test_document_metadata_is_mined_from_the_upstream_readme
    document = adapter.parse(ref_for(TARANATHA))
    assert_equal "History of Buddhism in India", document.title
    meta = document.metadata
    assert_equal "taranatha", meta["text_id"]
    assert_equal "Tāranātha Kun dga’ snying po (1575–1634)", meta["author"]
    assert_equal "History", meta["genre"]
    assert_equal "Tibet", meta["region"]
    assert_equal "machine", meta["pos_tagging"], "machine-tagged 2017–2020, not the SOAS gold"
    assert_equal({ "not_before" => 1608, "not_after" => 1608, "raw" => "Composed in 1608.",
                   "class" => "composition" }, meta["date"])
  end

  def test_the_soas_texts_are_marked_hand_tagged_and_cross_referenced
    meta = adapter.parse(ref_for(MILA)).metadata
    assert_equal "hand", meta["pos_tagging"]
    assert_equal "urn:nabu:soas-tibetan:mila", meta["same_text"],
                 "the same text and tokenization the soas-tibetan source holds"
    assert_equal 1488, meta.dig("date", "not_before"), "Completed in 1488."
  end

  def test_the_mdzangs_blun_translation_era_is_a_century_band
    meta = adapter.parse(ref_for(MDZANGS)).metadata
    assert_equal 801, meta.dig("date", "not_before")
    assert_equal 1000, meta.dig("date", "not_after")
    assert_equal "Religion", meta["genre"]
    refute meta.key?("author"), "upstream's 'Unknown' is no author claim"
  end

  # -- parse: the -en siblings -----------------------------------------------

  def test_mila_en_pairs_every_sentence
    english = adapter.parse(ref_for("#{MILA}-en"))
    assert_equal "eng", english.language
    assert_equal "translation", english.metadata["kind"]
    assert_equal "Quintman, Andrew", english.metadata["translator"]
    original = adapter.parse(ref_for(MILA))
    assert_equal(original.map { |passage| passage.urn.delete_prefix(MILA) },
                 english.map { |passage| passage.urn.delete_prefix("#{MILA}-en") })
    assert_match(/Little Boot Sole/, english.first.text)
  end

  def test_the_page_aligned_english_anchors_on_the_first_sentence_it_covers
    english = adapter.parse(ref_for("#{MDZANGS}-en"))
    assert_equal ["#{MDZANGS}-en:156b:T23558"], english.map(&:urn)
    assert_match(/Kaundinya/, english.first.text)
    original_suffixes = adapter.parse(ref_for(MDZANGS)).map { |passage| passage.urn.delete_prefix(MDZANGS) }
    assert_includes original_suffixes, ":156b:T23558", "show --parallel pairs on the anchor"

    marpa = adapter.parse(ref_for("#{MARPA}-en"))
    assert_equal ["#{MARPA}-en:001a:T1"], marpa.map(&:urn)
  end

  def test_texts_without_english_skip_by_rule
    [BU_STON, TARANATHA].each do |urn|
      assert_raises(Nabu::DocumentSkipped) { adapter.parse(ref_for("#{urn}-en")) }
    end
  end

  # -- store: idempotent load + the silver tier ------------------------------

  def test_loads_idempotently_into_the_store
    db = store_test_db
    source = create_source
    first = Nabu::Store::Loader.new(db: db, source: source).load_from(adapter, workdir: workdir)
    assert_equal 8, first.added, "5 originals + 3 English siblings (bu_ston-en, taranatha-en skip)"
    assert_equal 0, first.errored
    assert_equal 27, db[:passages].count, "4+4+5+4+4 xct + 1+1+4 eng"

    second = Nabu::Store::Loader.new(db: db, source: source).load_from(adapter, workdir: workdir)
    assert_equal 0, second.errored
    assert_equal 27, db[:passages].count
    assert_equal [1], db[:passages].distinct.select_map(:revision)
  ensure
    db&.disconnect
  end

  def test_lemma_rows_index_as_silver_in_xct
    db = store_test_db
    Nabu::Store::Loader.new(db: db, source: create_source).load_from(adapter, workdir: workdir)
    fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
    Nabu::Store::Indexer.rebuild!(catalog: db, fulltext: fulltext,
                                  lemma_tiers: { "classical-tibetan" => "silver" })
    rows = fulltext[Nabu::Store::Indexer::LEMMA_TABLE]
    assert_equal ["silver"], rows.select_map(:tier).uniq
    assert_equal ["xct"], rows.select_map(:language).uniq
    assert_includes rows.select_map(:lemma_raw), "སྟོན་"
  ensure
    fulltext&.disconnect
    db&.disconnect
  end

  # -- fetch: whole-repo git clone (local git, no network) -------------------

  def test_fetch_clones_the_repo_and_the_tree_is_discoverable
    Dir.mktmpdir("nabu-classical-tibetan-fetch") do |root|
      upstream = File.join(root, "upstream")
      FileUtils.cp_r(workdir, upstream)
      git = ->(*args) { Nabu::Shell.run("git", "-C", upstream, *args) }
      Nabu::Shell.run("git", "init", "-q", upstream)
      git.call("add", ".")
      git.call("-c", "user.email=test@test", "-c", "user.name=test", "commit", "-q", "-m", "seed")

      fetcher = adapter
      fetcher.define_singleton_method(:repo_url) { upstream }
      work = File.join(root, "canonical")
      report = fetcher.fetch(work)
      assert_match(/\A[0-9a-f]{40}\z/, report.sha)
      assert_equal 10, fetcher.discover(work).to_a.size
    end
  end

  # -- registry ----------------------------------------------------------------

  def test_registry_row_carries_the_posture
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["classical-tibetan"]
    refute_nil entry
    assert_equal "Nabu::Adapters::ClassicalTibetan", entry.adapter_class_name
    refute entry.wired, "wired only after the first real sync is verified"
    assert_equal "silver", entry.lemma_tier
    assert entry.translations
    assert_equal ["-en"], entry.siblings
    assert_equal "attribution", entry.manifest.license_class
    assert_match(/CC BY 4\.0/, entry.manifest.license)
  end

  private

  def ref_for(urn)
    adapter.discover(workdir).to_a.find { |ref| ref.id == urn } || flunk("no ref #{urn}")
  end

  def create_source
    Nabu::Store::Source.create(
      slug: "classical-tibetan", name: "Classical Tibetan Corpus",
      adapter_class: "Nabu::Adapters::ClassicalTibetan", license_class: "attribution"
    )
  end
end
