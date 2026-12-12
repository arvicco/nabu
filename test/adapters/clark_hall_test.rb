# frozen_string_literal: true

require "test_helper"

# Clark Hall's Concise Anglo-Saxon Dictionary (1916) on the
# GutenbergDictionary base. Trimmed-real fixture: byte-verbatim line ranges
# of the Gutenberg HTML edition (ebook 31543) — the head, the whole LIST OF
# SIGNS AND ABBREVIATIONS, the first 59 articles of A (with their sense
# paragraphs and a transcriber's note), an addenda article (ātorgeblǣd),
# wyrcan…wyred, the last articles of Y and the END marker — plus the
# plain-text twin's first lines.
class ClarkHallTest < Minitest::Test
  include StoreTestDB
  include GutenbergDictionaryChecks

  def gutenberg_adapter_class = Nabu::Adapters::ClarkHall
  def gutenberg_slug = "clark-hall"
  def gutenberg_ebook = 31_543
  def gutenberg_mirror_url = "https://gutenberg.pglaf.org/3/1/5/4/31543/31543-h/31543-h.htm"
  def gutenberg_language = "ang"
  def gutenberg_entry_count = 80

  def parser_census
    parser = Nabu::Adapters::ClarkHallParser.new
    parser.entries(File.join(gutenberg_fixtures, gutenberg_html))
    parser.census
  end

  # Every block of the region is accounted for: the sense paragraphs
  # continue their entry, the transcriber's [[…]] note is skipped by rule,
  # the letter heading, the blank spacer and the printer's colophon are
  # counted.
  def test_the_census_accounts_for_every_block
    assert_equal({ letter_heading: 1, entries: 80, continuations: 6, transcriber_note: 1, blank: 1, heading: 1 },
                 parser_census)
  end

  def test_wyrd_reads_with_its_ge_sign_grammar_gloss_and_sigla
    wyrd = gutenberg_entry("word_wyrd")
    assert_equal "±wyrd", wyrd.headword
    assert_equal "wyrd", wyrd.headword_folded
    assert_equal "fate, chance, fortune, destiny", wyrd.gloss
    assert_equal({ "grammar" => "f.", "ge_prefix" => "±", "sigla" => %w[Æ AO] }, wyrd.annotations)
    assert wyrd.body.start_with?("±wyrd f. (m? n?) fate, chance, fortune, destiny, Æ, AO: Fate, Providence")
  end

  def test_variants_and_the_strong_verb_class
    abbud = gutenberg_entry("word_abbud")
    assert_equal %w[a o], abbud.annotations["variants"]
    assert_equal "abbot", abbud.gloss
    assert_equal %w[BH Chr Æ], abbud.annotations["sigla"]

    bake = gutenberg_entry("word_aqbacan")
    assert_equal "ābacan", bake.headword
    assert_equal "ābacan^6", bake.key_raw
    assert_equal "abacan", bake.headword_folded
    assert_equal "6", bake.annotations["strong_verb_class"]
    assert_equal "ābacan^6 to bake, ÆH 2·268^9.", bake.body
  end

  # A numbered sense printed as its own paragraph continues the entry; its
  # link resolves onto the article that owns the anchor.
  def test_a_second_paragraph_continues_the_entry_and_links_resolve
    always = gutenberg_entry("word_aq")
    assert_equal ["ā I. (āwa, ō) adv. always, ever, at all, continuously, for ever, Æ, AO, CP. " \
                  "ā on ēcnisse; ā butan ende world without end: at any time: in any degree. [ON. ei, ey]",
                  "II. f. = ǣ"], always.body.lines(chomp: true)
    assert_equal %w[āwa ō], always.annotations["variants"]
    link = sole(always.crossrefs)
    assert_equal ["equals", "= ǣ", "ǣ"], [link.kind, link.label, link.target]
    assert_nil link.target_id, "ǣ is not in the trimmed fixture — the pointer keeps its folded form"
    assert_equal "ae", link.target_folded
  end

  def test_pointer_entries_without_an_anchor_fall_back_to_the_headword
    wyred = gutenberg_entry("wyred")
    assert_nil wyred.gloss
    assert_equal "wyred = werod", wyred.body
    plus = gutenberg_entry("+wyrdlian")
    assert_equal "+", plus.annotations["ge_prefix"]
    assert_equal "wyrdlian", plus.headword_folded
  end

  def test_a_link_to_an_entry_in_the_region_resolves_by_its_anchor
    abbad = gutenberg_entry("word_abbad")
    assert_equal %w[abbod abbot], abbad.annotations["variants"]
    link = sole(abbad.crossrefs)
    assert_equal ["equals", "== abbud", "word_abbud"], [link.kind, link.label, link.target_id]
  end

  def test_the_addenda_article_is_read_in_place_and_flagged
    poison = gutenberg_entry("word_aqtorgeblaeqd")
    assert_equal "swelling caused by poison", poison.gloss
    assert_equal true, poison.annotations["addition"]
    assert_equal ["Lcd"], poison.annotations["sigla"]
  end

  def test_the_transcribers_note_is_not_an_entry_and_not_a_body_line
    gutenberg_document.entries.each { |entry| refute_match(/first edition gives/, entry.body) }
  end

  def test_poetic_marks_ride_the_annotations
    assert_equal "†", gutenberg_entry("word_yqthmearh").annotations["poetic"]
  end
end
