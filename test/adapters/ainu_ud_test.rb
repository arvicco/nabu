# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "json"

# Nabu::Adapters::AinuUd: Universal Dependencies for Ainu
# (github.com/KoichiYasuoka/UD-Ainu) — the Kanazawa conversation
# dictionary (1898), Chiri Yukie's Ainu Shin'yōshū (1923), the Ainu
# Gorin meigi-kai of the Kaga family documents, Dobrotvorsky's appendix
# texts (1875) and the National Ainu Museum's publications (2020–2024).
#
# Fixture: whole real blocks of every upstream file, byte-verbatim (README):
# whole pages where citations are minted from the page, so the fixture's
# ids are the live ids.
class AinuUdTest < Minitest::Test
  include AdapterConformance
  include StoreTestDB

  FIXTURES = Nabu::TestSupport.fixtures("ainu-ud")
  PREFIX = "urn:nabu:ainu-ud:"

  def conformance_adapter = Nabu::Adapters::AinuUd.new
  def conformance_workdir = FIXTURES
  def conformance_expected_source_id = "ainu-ud"

  def adapter = conformance_adapter

  def documents
    @documents ||= adapter.discover(FIXTURES).to_h { |ref| [ref.id.delete_prefix(PREFIX), adapter.parse(ref)] }
  end

  def passage(doc, cite)
    documents.fetch(doc).find { |p| p.urn == "#{PREFIX}#{doc}:#{cite}" } || flunk("no #{doc}:#{cite}")
  end

  # -- discover ---------------------------------------------------------------

  def test_documents_follow_the_works_and_the_museum_publications
    stems = adapter.discover(FIXTURES).map { |ref| ref.id.delete_prefix(PREFIX) }
    assert_equal %w[kanazawa syos kagake dobrotvorsky nam-2020-03-31 nam-2020-04-24 nam-2022-06-25 nam-2024-03-01],
                 stems
  end

  def test_the_japanese_treebank_is_skipped_by_rule_and_counted
    skips = adapter.discovery_skips(FIXTURES)
    assert_equal 1, skips.skipped_by_rule
    assert_equal 0, skips.unrecognized
    assert_match(/\Aja_syos-ud-test\.conllu: skipped by rule — /, skips.notes.first)
    refute(adapter.discover(FIXTURES).any? { |ref| ref.path.end_with?("ja_syos-ud-test.conllu") })
  end

  def test_an_unknown_treebank_file_is_unrecognized_never_silent
    Dir.mktmpdir do |dir|
      FileUtils.cp(File.join(FIXTURES, "ja_syos-ud-test.conllu"), File.join(dir, "ain_new-ud-test.conllu"))
      skips = adapter.discovery_skips(dir)
      assert_equal 1, skips.unrecognized
      assert_empty adapter.discover(dir).to_a
    end
  end

  # -- the Ainu Shin'yōshū ----------------------------------------------------

  # The opening of the first kamuy yukar, the owl god's song, as Chiri
  # Yukie printed it (Ainu Shin'yōshū, 1923, p. 2: "Shirokanipe ranran
  # pishkan, konkanipe ranran pishkan" — 銀の滴降る降るまはりに、金の滴
  # 降る降るまはりに); the lemma column gives the modern spelling.
  def test_the_owl_gods_song_opens_the_book
    first = passage("syos", "SYOS_1_1-6")
    assert_equal "ain", first.language
    assert first.text.start_with?("“ Shirokanipe ranran pishkan, konkanipe ranran pishkan ” arian rekpo chiki kane")
    tokens = first.annotations["tokens"]
    assert_equal({ "id" => "6", "form" => "pishkan", "lemma" => "piskan", "upos" => "NOUN", "xpos" => "位置名詞",
                   "head" => "15", "deprel" => "obl", "misc" => "SpaceAfter=No" }, tokens[5])
    assert_equal "sirokani", tokens[1]["lemma"]
    assert_equal "「銀の滴降る降るまはりに、金の滴降る降るまはりに。」と云ふ歌を私は歌ひながら流に沿つて下り、" \
                 "人間の村の上を通りながら下を眺めると昔の貧乏人が今お金持になつてゐて、昔のお金持が今の貧乏人になつてゐる樣です。",
                 first.annotations["translations"]["text_ja"]
    assert_equal 6, first.annotations["text_ain"].size, "Chiri's six printed lines"
    assert_equal "“ Shirokanipe ranran pishkan, konkanipe", first.annotations["text_ain"].first
  end

  def test_the_empty_text_block_mints_no_passage
    doc = documents.fetch("syos")
    assert_equal 8, doc.count, "nine blocks, one an empty `# text =`"
    refute(doc.any? { |p| p.text.strip.empty? })
  end

  def test_compatibility_kanji_fold_to_nfc
    japanese = passage("syos", "SYOS_1_218-229").annotations["translations"]["text_ja"]
    assert japanese.unicode_normalized?(:nfc)
    refute_includes documents.fetch("syos").metadata["doc"], "\u{FA19}"
    assert_includes documents.fetch("syos").metadata["doc"], "知里幸惠"
  end

  # -- the conversation dictionary --------------------------------------------

  def test_dictionary_entries_are_cited_by_page_and_carry_their_japanese
    entry = passage("kanazawa", "1.1")
    assert_equal "Aekap", entry.text
    assert_equal({ "text_ja" => "アイサツスル(挨拶)" }, entry.annotations["translations"])
    assert_equal "1", entry.annotations["page"]
    assert_equal "ア", entry.annotations["section"]
    assert_equal "Iwange no an ruwe?", passage("kanazawa", "2.1").text
  end

  def test_a_phrase_without_japanese_rides_bare
    bare = passage("kanazawa", "35.9")
    assert_equal "Repun paye.", bare.text
    assert_nil bare.annotations["translations"]
  end

  # -- the Kaga family Gorin meigi-kai ----------------------------------------

  def test_the_katakana_gorin_carries_its_japanese_and_section_heading
    first = passage("kagake", "Gorin1-01")
    assert first.text.start_with?("ベケレモシリクルカタ")
    assert_equal "天下にあらゆる人の品を分て五つにして五倫といふ", first.annotations["translations"]["text_ja"]
    assert_equal "父子有親", first.annotations["section"]
    assert_equal "君臣有義", passage("kagake", "Gorin2-01").annotations["section"]
    assert_equal 4, documents.fetch("kagake").count, "the two heading blocks mint no passage"
  end

  # -- Dobrotvorsky ------------------------------------------------------------

  def test_dobrotvorskys_cyrillic_with_latin_lemmas
    first = passage("dobrotvorsky", "90.1")
    assert_equal "Танъ кота̀нъ охта̀ ута́са―анъ кусу́ а́реги анъ.".unicode_normalize(:nfc), first.text
    assert_equal "kotan", first.annotations["tokens"][1]["lemma"]
    assert_equal 8, documents.fetch("dobrotvorsky").count
    assert_equal({ "dialect" => "Sakhalin Ainu" }, documents.fetch("dobrotvorsky").metadata["facets"])
  end

  # -- the museum publications ------------------------------------------------

  def test_each_museum_publication_is_its_own_document
    guide = documents.fetch("nam-2020-03-31")
    assert_equal 5, guide.count
    assert_equal "セマパ", passage("nam-2020-03-31", "9.1").text
    assert_equal "Shiraoi", guide.metadata["place"]
    assert_equal "Tokyo", documents.fetch("nam-2024-03-01").metadata["place"]
    assert_equal "サスイシㇼ", passage("nam-2020-04-24", "1").text, "no page marks: counted from the start"
  end

  def test_unannotated_museum_sentences_are_passages_without_tokens
    bare = documents.fetch("nam-2020-04-24").select { |p| p.annotations["tokens"].empty? }
    assert_equal 12, bare.size
  end

  def test_a_block_with_two_text_lines_keeps_both_sentences
    joined = passage("nam-2022-06-25", "01.5")
    assert_equal "タン 白老町 アン ワ アウタ 登別市 アン ワ オロタ 真志保 ヘカトゥ。 " \
                 "サハ アナㇰネ 知里幸恵 ネ ワ 『アイヌ神謡集』 ヌイェ ルウェ ネ。", joined.text
  end

  # -- document metadata: the axes ---------------------------------------------

  def test_every_document_is_dated_scripted_and_kinded
    expected = {
      "kanazawa" => [1898, 1898, "Latn", "conversation dictionary"],
      "syos" => [1923, 1923, "Latn", "kamuy yukar"],
      "kagake" => [1801, 1900, "Kana", "moral primer"],
      "dobrotvorsky" => [1875, 1875, "Cyrl", "dictionary appendix texts"],
      "nam-2022-06-25" => [2022, 2022, "Kana", "museum publication"]
    }
    expected.each do |stem, (from, to, script, genre)|
      meta = documents.fetch(stem).metadata
      assert_equal [from, to], meta["date"].values_at("not_before", "not_after"), stem
      assert_equal script, meta["script"], stem
      assert_equal genre, meta["genre"], stem
      refute_nil meta["doc"], "#{stem}: upstream's # doc line rides verbatim"
    end
  end

  def test_tokens_and_annotations_are_nfc
    documents.each_value do |doc|
      doc.each do |p|
        json = JSON.generate(p.annotations)
        assert_equal json.unicode_normalize(:nfc), json, p.urn
      end
    end
  end

  # -- store ------------------------------------------------------------------

  def test_load_twice_is_idempotent
    db = store_test_db
    source = Nabu::Store::Source.create(slug: "ainu-ud", name: "UD Ainu",
                                        adapter_class: "Nabu::Adapters::AinuUd", license_class: "attribution")
    first = Nabu::Store::Loader.new(db: db, source: source).load_from(adapter, workdir: FIXTURES)
    assert_equal 8, first.added
    assert_equal 93, db[:passages].count
    second = Nabu::Store::Loader.new(db: db, source: source).load_from(adapter, workdir: FIXTURES)
    assert_equal 8, second.skipped
    assert_equal 93, db[:passages].count
    assert_equal [1], db[:passages].distinct.select_map(:revision)
  ensure
    db&.disconnect
  end

  # -- fetch: whole-repo git clone (local git, no network) --------------------

  def test_fetch_clones_the_repo_and_the_tree_is_discoverable
    Dir.mktmpdir("nabu-ainu-ud-fetch") do |root|
      upstream = File.join(root, "upstream")
      FileUtils.mkdir_p(upstream)
      Dir.glob(File.join(FIXTURES, "*.conllu")).each { |file| FileUtils.cp(file, upstream) }
      File.write(File.join(upstream, "LICENSE.txt"), "Attribution-ShareAlike 4.0 International\n")
      git = ->(*args) { Nabu::Shell.run("git", "-C", upstream, *args) }
      Nabu::Shell.run("git", "init", "-q", upstream)
      git.call("add", ".")
      git.call("-c", "user.email=test@test", "-c", "user.name=test", "commit", "-q", "-m", "seed")
      work = File.join(root, "canonical")
      fetcher = adapter
      fetcher.define_singleton_method(:repo_url) { upstream }
      report = fetcher.fetch(work)
      assert_match(/\A[0-9a-f]{40}\z/, report.sha)
      assert_equal 8, fetcher.discover(work).count
    end
  end

  # -- manifest + registry ----------------------------------------------------

  def test_manifest_records_the_license
    manifest = Nabu::Adapters::AinuUd.manifest
    assert_equal "attribution", manifest.license_class
    assert_includes manifest.license, "Attribution-ShareAlike 4.0 International"
    assert_includes manifest.license, "Koichi Yasuoka"
    assert_equal "conllu", manifest.parser_family
  end

  def test_registry_row_is_wired_core_on_the_japonic_desk
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["ainu-ud"]
    refute_nil entry
    assert_equal "Nabu::Adapters::AinuUd", entry.adapter_class_name
    assert entry.wired, "wired after the verified first sync of 2026-12-28"
    assert_equal ["japonic"], entry.axes
    assert_equal "core", entry.tier
    assert entry.cjk_index, "the Kaga Ainu is unspaced katakana: the bigram lane makes its words findable"
  end

  def test_the_translations_lane_reads_the_japanese
    specs = Nabu::TranslationKeys.specs_for("ainu-ud")
    layers = Nabu::TranslationKeys.layers(passage("kanazawa", "1.1").annotations, specs)
    assert_equal [["translations.text_ja", "アイサツスル(挨拶)"]], layers
  end
end
