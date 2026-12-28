# frozen_string_literal: true

require "test_helper"

# A word a stored text splits with an inscription's line stroke or an
# editor's bracket is one token of the passage's index form
# (Normalize.join_split_words, Passage#text_normalized). The strings are
# held text, read off the live library on 2026-12-28.
class NormalizeSplitWordsTest < Minitest::Test
  N = Nabu::Normalize

  def index_form(text, language)
    Nabu::Passage.new(urn: "urn:nabu:t:1", language: language, text: text,
                      sequence: 0).text_normalized
  end

  # aio 2034 (an ephebic monument, AD 194/5), line 10: the line stroke.
  def test_a_line_stroke_inside_a_word_joins_it
    assert_equal "υπογραμματευσ", index_form("ὑπογραμ/ματεύς", "grc")
  end

  # aio 1320, line 13: the vertical bar.
  def test_a_vertical_bar_inside_a_word_joins_it
    assert_includes index_form("λυ[…]ε[…]λ[…]ρ[…] ἀπόμ|ετρα", "grc"), "απομετρα"
  end

  # CEIPoM 1047 (Oscan): a line stroke and an editor's supplement in one line.
  def test_strokes_and_supplied_letters_join_and_spaced_strokes_still_separate
    form = index_form("μεfιτει μαραϲ / ϲταλλιεϲ βρα/τειϲ δατ[α]ϲ", "osc")
    assert_equal "μεfιτει μαραϲ / ϲταλλιεϲ βρατειϲ δαταϲ", form
  end

  # A papyrus translation (ddbdp bgu 2 414): a restoration that opens
  # mid-word; a lacuna mark between brackets is no letter and stays apart.
  def test_a_restoration_opening_mid_word_joins_it
    assert_includes index_form("[Im x. Jahr des] Imperator [Caesar L]ucius Aurelius", "deu"), "caesar lucius"
    assert_equal "λυ[…]ε", index_form("λυ[…]ε", "grc")
  end

  # Held Sanskrit (GRETIL, SARIT) glues a round group to a word two ways:
  # letters supplied INSIDE the word, with letters after the closing
  # parenthesis (pratha(ma)meva, ka(tha)m) — joined; and an alternative
  # reading or a supplied ending at the word's END (caiva(vyasam),
  # nti(tti), tas(min)) — left as separate tokens, so every word the index
  # found before the join it still finds.
  def test_a_round_group_inside_a_word_joins_it
    assert_includes index_form("prathamameva", "san"), "prathamameva"
    assert_includes index_form("pratha(ma)meva", "san"), "prathamameva"
    assert_includes index_form("ka(tha)m", "san"), "katham"
  end

  def test_a_round_group_at_a_words_end_stays_apart
    assert_equal "devim sarasvatim caiva(vyasam) tato", index_form("devīṃ sarasvatīṃ caiva(vyāsaṃ) tato", "san")
    assert_equal "nti(tti)", index_form("nti(tti)", "san")
    assert_equal "tas(min)", index_form("tas(min)", "san")
    assert_equal "caiva(vyasam)", N.join_split_words("caiva(vyasam)", language: nil)
  end

  # Square brackets keep the join wherever they close.
  def test_square_brackets_join_at_a_words_end_too
    assert_equal "δαταϲ", index_form("δατ[αϲ]", "osc").delete("]")
  end

  def test_numbers_and_spaced_marks_keep_separating
    assert_equal "194/5 und dis / manibus", index_form("194/5 und Dis / Manibus", "deu")
  end

  # Cuneiform transliteration writes alternative readings with the stroke
  # (achemenet: "ki/di"); only brackets join there.
  def test_the_stroke_stays_a_reading_mark_where_a_transcription_writes_one
    assert_includes index_form("ki/di x i-din", "akk"), "ki/di"
    assert_includes index_form("šar-r[u]", "akk"), "ru"
  end

  # The CCMH txt texts write Cyrillic letters with "(" and "&": nothing
  # of theirs is joined (Suprasliensis 1.1.1.1, the ccmh fixture).
  def test_a_source_that_writes_letters_with_the_marks_is_left_alone
    passage = Nabu::Passage.new(urn: "urn:nabu:ccmh:suprasliensis:1.1.1.1", language: "chu",
                                text: "my(ix& bo (ot& boga", sequence: 0)
    assert_includes passage.text_normalized, "my(ix&"
  end

  def test_an_adapters_own_derivation_is_joined_too
    passage = Nabu::Passage.new(urn: "urn:nabu:t:1", language: "grc", text: "x", sequence: 0,
                                text_normalized: "υπογραμ/ματευσ")
    assert_equal "υπογραμματευσ", passage.text_normalized
    assert_equal "υπογραμματευσ", N.passage_form("ὑπογραμ/ματεύς", language: "grc")
  end

  # The query side: a query typed as the stone writes the word also reads
  # it joined, so it finds the word in passages indexed either way.
  def test_a_query_typed_with_the_stroke_also_reads_the_joined_word
    search = Nabu::Query::Search.allocate
    variants = search.send(:joined_variants, N.query_forms("ὑπογραμ/ματεύς"), lang: nil)
    assert_includes variants, "υπογραμ/ματευς"
    assert_includes variants, "υπογραμματευς"
    joined = search.send(:joined_variants, N.query_forms("pratha(ma)meva"), lang: "san")
    assert_includes joined, "prathamameva"
    ending = search.send(:joined_variants, N.query_forms("caiva(vyasam)"), lang: "san")
    refute_includes ending, "caivavyasam)", "a round group at a word's end is never read joined"
  end
end
