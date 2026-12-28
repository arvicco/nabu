# frozen_string_literal: true

require "test_helper"
require "json"

# Nabu::LetterDescent — a letter's parent and child letters as edges, read
# from one Translingual character entry of English Wiktionary: its
# structured Descendants list, and the house phrasings of its etymology
# paragraph. Every record is a real line of the held extraction
# (test/fixtures/wiktionary-mul/descent-lines.jsonl).
class LetterDescentTest < Minitest::Test
  RECORDS = File.foreach(File.join(Nabu::TestSupport.fixtures("wiktionary-mul"), "descent-lines.jsonl"))
                .map { |line| JSON.parse(line) }.to_h { |record| [record["word"], record] }.freeze

  def prose(word)
    Nabu::LetterDescent.prose_edges(headword: word, text: RECORDS.fetch(word)["etymology_text"])
  end

  def tree(word)
    Nabu::LetterDescent.tree_edges(headword: word, descendants: RECORDS.fetch(word)["descendants"])
  end

  def pairs(edges) = edges.map { |edge| [edge.child, edge.parent, edge.relation] }

  def test_a_chain_of_from_clauses_climbs_letter_by_letter
    assert_equal [%w[A 𐌀 from], %w[𐌀 Α from], ["Α", "𐤀", "derived from"], %w[𐤀 𓃾 from]], pairs(prose("A"))
    aleph = prose("A")[2]
    assert_equal "Phoenician letter", aleph.parent_label
    assert_equal "ʾ", aleph.parent_roman
    assert_equal "aleph", aleph.parent_name
    assert_equal "Ancient Greek letter", aleph.child_label
    assert_equal "derived from the Phoenician letter 𐤀 (ʾ, “aleph”)", aleph.said
    assert_equal "prose", aleph.basis
    refute aleph.uncertain
  end

  def test_a_modification_and_a_variant_are_named_as_such
    assert_equal [["J", "I", "modified from"], %w[I 𐌉 from]], pairs(prose("J")).first(2)
    assert_equal [["𐌀", "Α", "variant of"], ["Α", "𐤀", "ultimately from"]], pairs(prose("𐌀"))
    assert_equal [["a", "A", "modified from"]], pairs(prose("a")), "Modification of capital A"
    assert_equal [["ሊ", "ለ", "modified from"]], pairs(prose("ሊ"))
  end

  def test_a_clause_that_states_no_descent_is_passed_over_and_the_chain_stays
    assert_equal [["א", "𐡀", "modified from"], ["𐡀", "𐤀", "ultimately from"]], pairs(prose("א")),
                 "closely related to Syriac ܐ and Arabic ا is kinship, not descent"
  end

  def test_a_hedge_marks_its_clause_uncertain_and_alternatives_after_or_are_not_read
    edges = prose("ᚲ")
    assert_equal [%w[ᚲ 𐌊 from]], pairs(edges)
    assert edges.first.uncertain
    assert_equal "Old Italic", edges.first.parent_label
    edges = prose("𑀅")
    assert_equal [%w[𑀅 𐡀 from]], pairs(edges), "Compare Hebrew א: a later sentence is not read"
    assert edges.first.uncertain
  end

  def test_the_letter_named_in_brackets_is_taken_when_the_words_before_it_name_no_letter
    assert_equal [["ᚨ", "𐌀", "inherited from"]], pairs(prose("ᚨ"))
    assert_equal [["अ", "𑀅", "ultimately from"]], pairs(prose("अ"))
  end

  def test_a_subject_that_is_a_variant_of_a_letter_names_it
    omega = File.foreach(File.join(Nabu::TestSupport.fixtures("wiktionary-grc"), "descent-lines.jsonl"))
                .map { |line| JSON.parse(line) }.find { |record| record["word"] == "Ω" }
    edges = Nabu::LetterDescent.prose_edges(headword: "Ω", text: omega["etymology_text"])
    assert_equal [["Ω", "Ο", "variant of"]], pairs(edges),
                 "“The most common uppercase form is a variant of omicron (Ο)” (the Ancient Greek entry)"
    assert_equal "omicron", edges.first.parent_name, "the name written before the bracketed letter"
    assert_nil edges.first.parent_label
  end

  def test_source_unknown_gives_nothing
    assert_empty prose("Ⱀ")
  end

  def test_a_letter_unicode_does_not_encode_ends_the_chain_and_a_romanization_is_no_letter
    assert_empty prose("𑼄"), "From the Pallava letter (a): (a) is a romanization; the Brahmi step is the Pallava " \
                             "letter's, not 𑼄's"
  end

  def test_a_sentence_about_a_letters_parts_states_no_descent_of_its_own
    assert_empty prose("ਐ"), "ਅ + ੈ, with ਅ from …: the chain is ਅ's, not ਐ's"
  end

  def test_a_borrowing_is_read_and_an_alternative_after_or_is_uncertain
    assert_equal [["Y", "Υ", "borrowed from"]], pairs(prose("Y"))
    edges = prose("ⰰ")
    assert_equal [%w[ⰰ 𐤀 from]], pairs(edges)
    assert edges.first.uncertain, "… or the sign of the cross"
  end

  def test_the_descendants_list_hangs_each_letter_from_the_nearest_letter_above_it
    edges = tree("𐌀")
    assert_equal [%w[A 𐌀 descendant], %w[ᚨ 𐌀 descendant]], pairs(edges)
    assert_equal "Latin script", edges.first.child_label
    assert_equal "descendants", edges.first.basis
    deep = tree("𑀅")
    devanagari = deep.find { |edge| edge.child == "अ" }
    assert_equal "𑀅", devanagari.parent
    assert_equal %w[Gupta Nagari], devanagari.through, "the wordless grouping nodes are kept"
    modi = deep.find { |edge| edge.child == "𑘁" }
    assert_equal "अ", modi.parent, "Modi hangs from Devanagari, not from Brahmi"
    assert_empty modi.through
  end

  def test_letter_takes_one_letter_and_refuses_words
    assert Nabu::LetterDescent.letter?("A")
    assert Nabu::LetterDescent.letter?("𐤀")
    assert Nabu::LetterDescent.letter?("ـعـ")
    refute Nabu::LetterDescent.letter?("waw")
    refute Nabu::LetterDescent.letter?("PS")
    refute Nabu::LetterDescent.letter?("ꝛc.")
    refute Nabu::LetterDescent.letter?("*ব")
    refute Nabu::LetterDescent.letter?("Υυ"), "a pair is two letters"
    refute Nabu::LetterDescent.letter?("తాను"), "a word with its vowel signs is no letter"
  end
end
