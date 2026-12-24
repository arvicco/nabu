# frozen_string_literal: true

require "test_helper"

# The freem-tsv parser family: the FreEM LPM corpora's token-per-line TSV
# (form, lemma, POS, then either the CATTEX morphology string or Presto's
# four named-entity columns and a Wikidata id). A passage is one sentence —
# a blank-line block in presto_max, a run closed by strong punctuation
# (PONfrt) in the CATTEX files; the reading text is the forms joined by
# French spacing; lemma, POS and morphology ride as tokens, the entity spans
# as entity records. Fixtures: test/fixtures/freem/README.md.
class FreemTsvParserTest < Minitest::Test
  FIXTURES = Nabu::TestSupport.fixtures("freem")

  def parser = Nabu::Adapters::FreemTsvParser.new

  def read(relative) = File.read(File.join(FIXTURES, relative), encoding: "UTF-8")

  # -- CATTEX: sentences closed by strong punctuation --------------------------

  def test_cattex_sentences_close_at_strong_punctuation
    text = read("Data/presto_gold/presto_gold_v2.tsv")
    sentences = parser.sentences(text, scheme: :cattex)
    assert_equal ["SAULSAYE.", "EGLOGUE, DE LA VIE SOLITAIRE.", "A LYON, Par Jean de Tournes.", "1547.",
                  "SAULSAYE."], sentences.map(&:text)
  end

  def test_cattex_tokens_carry_lemma_pos_and_morphology
    sentence = parser.sentences(read("Data/presto_gold/presto_gold_v2.tsv"), scheme: :cattex)[1]
    eglogue, comma = sentence.tokens.first(2)
    assert_equal({ "form" => "EGLOGUE", "lemma" => "églogue", "pos" => "NOMcom", "msd" => "NOMB.=s|GENRE=f" },
                 eglogue)
    assert_equal({ "form" => ",", "lemma" => ",", "pos" => "PONfbl" }, comma, "MORPH=empty decodes nothing")
  end

  def test_a_placeholder_lemma_is_kept_apart_from_the_lemma
    year = parser.sentences(read("Data/presto_gold/presto_gold_v2.tsv"), scheme: :cattex)[3].tokens.first
    assert_equal({ "form" => "1547", "lemma_tag" => "@card", "pos" => "PROcar", "msd" => "NOMB.=x|GENRE=x" }, year)
  end

  def test_french_spacing_joins_elisions_and_clitics
    assert_equal "Ami, j'ai beau rêver, toute ma rêverie",
                 parser.detokenize(["Ami", ",", "j'", "ai", "beau", "rêver", ",", "toute", "ma", "rêverie"])
    assert_equal "Que dit-il ? (bien) Belles-Lettres ; oui…",
                 parser.detokenize(["Que", "dit", "-il", "?", "(", "bien", ")", "Belles", "-", "Lettres", ";",
                                    "oui", "…"])
  end

  def test_crlf_rows_and_a_text_without_closing_punctuation
    sentences = parser.sentences(read("Data/setaf/CRRPV19_Faictz_gold.tsv"), scheme: :cattex)
    assert sentences.first.text.start_with?("¶ Les faictz de Jesus Christ et du Pape /")
    refute sentences.last.text.empty?, "the trailing run without strong punctuation is still a sentence"
    gallica = parser.sentences(read("Data/Gallicorpora/gallicorpora-18-btv1b8613380t.tsv"), scheme: :cattex)
    assert_equal "Voici un petit conte indien qui renferme plus de vérités que bien des histoires.", gallica.first.text
    refute(gallica.flat_map(&:tokens).any? { |token| token.values.any? { |value| value.include?("\r") } })
  end

  # -- Presto: blank-line sentences, entities --------------------------------

  # The Flores text of the presto_max fixture: the rows after its marker,
  # up to the next text's marker.
  def flores
    lines = read("Data/presto_max/presto_max_v7.1.txt").lines
    stop = lines.index { |line| line.start_with?("1578_Lery_Bresil.tsv") }
    lines[2...stop].join
  end

  def test_presto_sentences_are_blank_line_blocks_and_headers_are_skipped
    sentences = parser.sentences(flores, scheme: :presto)
    assert_equal 3, sentences.size
    assert sentences.first.text.start_with?("GRIMALTE AMANT DE LA dame Gradisse narre sommairement")
    assert sentences.first.text.end_with?("Chapitre premier.")
    assert_equal({ "form" => "narre", "lemma" => "narrer", "pos" => "Vvc" }, sentences.first.tokens[6])
  end

  def test_presto_entity_spans_with_their_wikidata_ids
    first, second = parser.sentences(flores, scheme: :presto)
    assert_equal({ "type" => "pers", "subtype" => "pers.ind", "text" => "dame Gradisse", "key" => "dame Gradisse" },
                 first.entities[1])
    boccace = second.entities.find { |entity| entity["text"] == "Boccace" }
    assert_equal({ "type" => "pers", "subtype" => "pers.ind", "text" => "Boccace", "key" => "Boccace",
                   "identity" => "Q1402" }, boccace)
    assert_equal(["Jehan de Flores", "Grimalte", "Flamecte", "Boccace", "Pãphille"],
                 second.entities.map { |entity| entity["text"] })
  end
end
