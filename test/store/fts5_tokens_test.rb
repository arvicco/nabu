# frozen_string_literal: true

require "test_helper"

# Nabu::Store::Fts5Tokens — the main lane's token streams asked of SQLite
# itself. Pinned against a REAL passages_fts built by the Indexer: the
# stream this class reads back is what a phrase MATCH sees.
class Fts5TokensTest < Minitest::Test
  def setup
    @tokens = Nabu::Store::Fts5Tokens.new
  end

  def teardown
    @tokens.close
  end

  def test_the_tokenizer_spec_is_passages_fts_verbatim
    tokens = Nabu::Store::Fts5Tokens
    assert_includes Nabu::Store::Indexer::CREATE_TABLE, "tokenize = #{tokens.quoted(tokens::MAIN_TOKENIZE)}"
    old = Nabu::Store.connect_fulltext("sqlite::memory:")
    Nabu::Store::FoldVersion.record!(old, Nabu::Normalize::LEGACY_FOLD_VERSION)
    assert_includes Nabu::Store::Indexer.create_table_sql(old), "tokenize = #{tokens.quoted(tokens::LEGACY_TOKENIZE)}",
                    "an index in an old-version file keeps the old tokenizer"
    assert_equal tokens::LEGACY_TOKENIZE, Nabu::Normalize.with_fold_version(1) { tokens.main_tokenize }
  ensure
    old&.disconnect
  end

  # From fold version 2 the combining marks are word characters: a
  # Brahmic word, its vowel signs and virama kept by the fold, is one
  # token. The old tokenizer cut நீதி at each sign.
  def test_a_brahmic_word_is_one_token_under_the_new_tokenizer
    legacy = Nabu::Store::Fts5Tokens.new(tokenize: Nabu::Store::Fts5Tokens::LEGACY_TOKENIZE)
    assert_equal [%w[நீதி], %w[नमस्ते], %w[ไม่]], @tokens.streams(%w[நீதி नमस्ते ไม่])
    assert_equal %w[ந த], legacy.streams(%w[நீதி]).first
  ensure
    legacy&.close
  end

  # Every other script's marks are folded away before the tokenizer sees
  # the text, so its index form tokenizes exactly as before — one real
  # word per script, through the fold of its language.
  def test_other_scripts_tokenize_as_before
    legacy = Nabu::Store::Fts5Tokens.new(tokenize: Nabu::Store::Fts5Tokens::LEGACY_TOKENIZE)
    { "lat" => "Arma virumque canō, Trōiae", "grc" => "μῆνιν ἄειδε θεὰ Πηληϊάδεω", "hbo" => "בְּרֵאשִׁ֖ית בָּרָ֣א",
      "ara" => "قُلْ هُوَ ٱللَّهُ أَحَدٌ", "san" => "धर्मक्षेत्रे कुरुक्षेत्रे",
      "xct" => "བྱང་ཆུབ་སེམས་དཔའ" }.each do |language, text|
      folded = Nabu::Normalize.search_form(text, language: language)
      assert_equal legacy.streams([folded]), @tokens.streams([folded]), language
      assert_equal Nabu::Normalize.with_fold_version(1) { Nabu::Normalize.search_form(text, language: language) },
                   folded, "#{language}: the index form itself is unchanged"
    end
  ensure
    legacy&.close
  end

  def test_streams_fold_like_unicode61_not_like_the_ruby_regex
    streams = @tokens.streams(["Abc ÉCOLE", "λόγος ἐπʼ ἐπ’", "áb", "學而時習之 不亦說乎", ""])
    assert_equal %w[abc ecole], streams[0], "case and diacritics fold"
    assert_equal %w[λόγοσ ἐπʼ ἐπ], streams[1], "final sigma maps; U+02BC is a letter, U+2019 a separator"
    assert_equal %w[ab], streams[2], "a combining diacritic stays inside the token and is stripped"
    assert_equal %w[學而時習之 不亦說乎], streams[3], "a Han run is one token"
    assert_empty streams[4]
  end

  def test_streams_survive_batches_in_order
    texts = Array.new(Nabu::Store::Fts5Tokens::BATCH + 3) { |i| "w#{i} x" }
    streams = @tokens.streams(texts)
    assert_equal texts.size, streams.size
    assert_equal %w[w0 x], streams.first
    assert_equal ["w#{texts.size - 1}", "x"], streams.last
  end

  def test_fold_is_per_token_and_nil_when_the_tokenizer_splits
    assert_equal ["λογοσ", "學", nil], @tokens.fold(%w[λογος 學 a-b])
    assert_equal ["λογοσ"], @tokens.fold(["λογος"]), "memoized answers agree"
  end
end
