# frozen_string_literal: true

require "test_helper"

# Mayhew & Skeat's Concise Dictionary of Middle English (1888) on the
# GutenbergDictionary base. Trimmed-real fixture: byte-verbatim line ranges
# of the Gutenberg HTML edition (ebook 10625) — the head, the Clarendon
# Press glossaries and the FULL LIST OF AUTHORITIES (the sigla keys), the
# first 22 articles of A (with two addenda articles), Bede-man … Bede-sang
# (an authors' note), Disciplesse … Disclose (a transcriber's note),
# Sweuen … Sweuening, the last article of Ȝ and the chapter that closes the
# region — plus the plain-text twin's first lines.
class MayhewSkeatTest < Minitest::Test
  include StoreTestDB
  include GutenbergDictionaryChecks

  def gutenberg_adapter_class = Nabu::Adapters::MayhewSkeat
  def gutenberg_slug = "mayhew-skeat"
  def gutenberg_ebook = 10_625
  def gutenberg_mirror_url = "https://gutenberg.pglaf.org/1/0/6/2/10625/10625-h/10625-h.htm"
  def gutenberg_language = "enm"
  def gutenberg_entry_count = 34

  def test_the_census_accounts_for_every_block
    parser = Nabu::Adapters::MayhewSkeatParser.new
    parser.entries(File.join(gutenberg_fixtures, gutenberg_html))
    assert_equal({ letter_heading: 1, entries: 34, continuations: 1, transcriber_note: 2 }, parser.census)
  end

  def test_sweuen_reads_with_its_forms_etymology_and_sigla
    dream = gutenberg_entry("word_sweuen")
    assert_equal "Sweuen", dream.headword
    assert_equal "sweuen", dream.headword_folded
    assert_equal "dream", dream.gloss
    assert_equal({ "grammar" => "sb.", "forms" => %w[sweuene swefnes], "etymology" => "AS. swefen: OS. sweban.",
                   "sigla" => %w[S C2 S2 P W] }, dream.annotations)
  end

  # Homographs are told apart by the transcribers' anchors.
  def test_homographs_carry_the_edition_anchors
    assert_equal %w[word_disclaundre_vb word_disclaundre_sb],
                 gutenberg_document.entries.select { |entry| entry.headword == "Disclaundre" }.map(&:entry_id)
    assert_equal "evil fame", gutenberg_entry("word_disclaundre_sb").gloss
  end

  # The authors' note under Beden continues the article; the transcriber's
  # note under Disclaundre is skipped by rule.
  def test_the_authors_note_continues_and_the_transcribers_note_is_dropped
    assert_equal "Note that many of the above forms are confused with those of the verb Bidden.",
                 gutenberg_entry("word_beden").body.lines(chomp: true).last
    gutenberg_document.entries.each { |entry| refute_match(/Printed between/, entry.body) }
  end

  def test_links_resolve_onto_the_prefix_articles_and_keep_their_pointer_word
    abaue = gutenberg_entry("word_abaue")
    assert_equal([["related", "A- 9", "word_a_prefix_9"], ["see", "See Abasshen", "word_abasshen"]],
                 abaue.crossrefs.map { |link| [link.kind, link.label, link.target_id] })
    assert_equal %w[NED HD JD Brachet], abaue.annotations["sigla"]
  end

  def test_an_authority_with_its_own_full_stop_keeps_it
    assert_equal %w[MD S Cotg. Ducange], gutenberg_entry("word_discipline").annotations["sigla"]
  end

  def test_the_addenda_articles_are_read_in_place_and_flagged
    ever = gutenberg_entry("word_a_adv")
    assert_equal "ever", ever.gloss
    assert_equal true, ever.annotations["addition"]
    assert_nil gutenberg_entry("word_a_prep_1").annotations["addition"]
  end

  def test_the_prefix_numbers_stay_out_of_the_gloss
    assert_equal "adding intensity to the notion of the verb", gutenberg_entry("word_a_prefix_1").gloss
  end
end
