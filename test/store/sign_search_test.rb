# frozen_string_literal: true

require "test_helper"
require "support/sign_search_shelves"
require "tmpdir"

# Store::SignSearch: the sign search index the sign lookup reads to find
# signs by component, by sense and by the Han readings the reading lane
# does not search (Cantonese, Korean, Vietnamese, Middle and Old Chinese).
# Built wholesale from the held shelves and sign lists; counts first,
# replaces in one step, and an empty build is an error that leaves the
# index as it was.
class SignSearchStoreTest < Minitest::Test
  include StoreTestDB
  include SignSearchShelves

  Builder = Nabu::Store::SignSearch

  def setup
    @catalog = load_sign_shelves(store_test_db)
  end

  def build
    with_sign_canonical { |dir| Builder.rebuild!(catalog: @catalog, canonical_dir: dir) }
  end

  def rows(script, kind, key)
    @catalog[:sign_search].where(script: script, kind: kind, key: key)
  end

  def signs(script, kind, key) = rows(script, kind, key).select_map(:sign).uniq.sort

  # -- Han ----------------------------------------------------------------

  def test_han_components_follow_the_description_sequences_through_their_components
    build
    assert_equal %w[本 材 村 林 校 棄], signs("han", "component", "木")
    assert_equal %w[本 林 棄], rows("han", "component", "木").where(field: "ids").select_map(:sign).sort
    assert_equal "kradfile", rows("han", "component", "木").where(sign: "村").get(:field),
                 "KRADFILE's component lists stand beside the description sequences"
    depth = rows("han", "component", "十").where(sign: "棄").get(:depth)
    assert_equal 2, depth, "十 sits inside 木 inside 棄: deeper than a direct component"
    assert_equal 1, rows("han", "component", "木").where(sign: "林").get(:depth)
    assert_equal "⿰木木", rows("han", "component", "木").where(sign: "林").get(:text)
  end

  def test_ids_operators_and_the_character_itself_are_never_components
    build
    assert_empty signs("han", "component", "⿰")
    refute_includes signs("han", "component", "一"), "一", "一 decomposes to itself"
  end

  def test_han_senses_come_from_every_gloss_shelf
    build
    assert_equal %w[天], signs("han", "sense", "sky")
    fields = rows("han", "sense", "sky").select_map(:field).sort
    assert_equal %w[KANJIDIC2 Unihan], fields
    assert_includes signs("han", "sense", "water"), "瀾", "Baxter–Sagart's gloss"
    assert_includes signs("han", "sense", "person"), "人", "KANJIDIC2 meaning"
  end

  def test_han_readings_by_language
    build
    assert_equal %w[一], signs("han", "reading", "jat")
    assert_equal "jat1", rows("han", "reading", "jat").get(:text)
    assert_equal %w[一], signs("han", "reading", "il")
    assert_equal %w[一], signs("han", "reading", "일")
    assert_equal %w[一], signs("han", "reading", "nhat")
    assert_equal "middle-chinese", rows("han", "reading", "'oj").get(:field)
    assert_includes signs("han", "reading", "qə"), "埃", "Old Chinese *qˤə, folded plain"
    assert_equal "*qˤə", rows("han", "reading", "qə").where(sign: "埃").get(:text)
  end

  # -- cuneiform ------------------------------------------------------------

  def test_cuneiform_compounds_file_their_atoms
    build
    assert_equal %w[|AB.ŠEŠ| |UD.ŠEŠ.KI| |ŠEŠ.AB| |ŠEŠ.KI| |ŠEŠ.NA|], signs("cuneiform", "component", "ŠEŠ")
    assert_equal %w[|AN.SAG@g| |A×AN|], signs("cuneiform", "component", "AN")
    assert_equal %w[|AN.SAG@g|], signs("cuneiform", "component", "SAG"), "a modified atom files its base"
  end

  def test_what_a_reader_types_for_a_sign_is_filed_under_its_name
    build
    assert_equal %w[ŠEŠ], signs("cuneiform", "name", "𒋀"), "the glyph"
    assert_includes signs("cuneiform", "name", "šeš"), "ŠEŠ", "a value as OSL spells it"
    assert_equal ["𓈖"], signs("hieroglyph", "name", "N35"), "a Gardiner code"
  end

  def test_cuneiform_senses_from_the_cdli_glosses_and_wiktionary
    build
    assert_includes signs("cuneiform", "sense", "brother"), "ŠEŠ"
    texts = rows("cuneiform", "sense", "brother").select_map(:text)
    assert_includes texts, "šeš: n. brother"
  end

  # -- hieroglyphs ------------------------------------------------------------

  def test_hieroglyph_senses_from_the_function_and_the_description
    build
    assert_equal ["𓈖"], signs("hieroglyph", "sense", "water")
    assert_equal "description", rows("hieroglyph", "sense", "water").get(:field)
    assert_equal ["𓅃"], signs("hieroglyph", "sense", "horus")
    assert_equal 0, rows("hieroglyph", "sense", "horus").get(:depth), "a logogram's sense is what it means"
    assert_empty signs("hieroglyph", "sense", "logogram"), "the role is not the sense"
  end

  # -- the build ---------------------------------------------------------------

  def test_the_build_counts_its_parts_and_stamps
    summary = build
    assert_nil summary.problem
    assert_equal @catalog[:sign_search].count, summary.rows
    assert summary.parts["han component"].positive?
    assert_equal summary.parts["han sense"].to_s, @catalog[:sign_search_stamps].where(key: "rows:han sense").get(:value)
    assert_match(/\Asign search \d+ rows — /, Builder.report_line(summary))
  end

  def test_the_build_replaces_the_index_whole
    @catalog[:sign_search].insert(script: "han", kind: "sense", key: "stale", sign: "X", depth: 0)
    first = build
    assert_empty signs("han", "sense", "stale"), "a row of the old index does not survive"
    assert_equal first.rows, build.rows, "a second build gives the same index"
  end

  def test_an_empty_build_is_an_error_and_leaves_the_index_as_it_was
    build
    held = @catalog[:sign_search].count
    summary = Builder.rebuild!(catalog: store_test_db, canonical_dir: nil)
    assert_match(/no sign data/, summary.problem)
    assert_match(/NOT BUILT/, Builder.report_line(summary))
    assert_equal held, @catalog[:sign_search].count
  end

  def test_the_character_postings_weigh_each_glyph
    Dir.mktmpdir do |dir|
      path = File.join(dir, "fulltext.sqlite3")
      fulltext = Sequel.connect("sqlite://#{path}")
      fulltext.create_table(:char_postings) do
        Integer :source_id
        String :char
        String :language
        Integer :docs
      end
      fulltext[:char_postings].import(%i[source_id char language docs],
                                      [[1, "林", "lzh", 7], [2, "林", "jpn", 5], [1, "本", "lzh", 2],
                                       [Nabu::Store::Indexer::POSTINGS_CLASS_SOURCE, "林", "v2", 99]])
      fulltext.disconnect
      with_sign_canonical do |canonical|
        Builder.rebuild!(catalog: @catalog, canonical_dir: canonical, fulltext_path: path)
      end
    end
    weights = rows("han", "component", "木").select_hash(:sign, :weight)
    assert_equal 12, weights["林"], "summed over sources, the class stamp left out"
    assert_equal 2, weights["本"]
    assert_equal 0, weights["棄"]
  end

  # -- the folds --------------------------------------------------------------

  def test_words_fold_case_accents_and_plurals
    assert_equal %w[water], Builder.words("Waters")
    assert_equal %w[high water flood], Builder.words("n. high water, flood")
    assert_equal %w[cafe], Builder.words("Café")
  end

  def test_reading_keys
    assert_equal "seoi", Builder.reading_key("cantonese", "seoi2")
    assert_equal "thuy", Builder.reading_key("vietnamese", "thuỷ")
    assert_equal "xaw", Builder.reading_key("middle-chinese", "xawX")
    assert_equal "qhuʔ", Builder.reading_key("old-chinese", "*qʰˤuʔ")
  end
end
