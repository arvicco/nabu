# frozen_string_literal: true

require "test_helper"

# The full Brown–Driver–Briggs on the SefariaLexicon base, read out of the
# sefaria-lexicons module fixture: its 5 "BDB Dictionary" documents (א, אָב,
# אָוָה with its Piel/Hithpael stems, אַלּוּף² with a chapter ref, מָצַץ whose
# body pointing is not NFC-stable), verbatim bytes; the module fixture's
# "BDB Augmented Strong" specimen (what hebrew-lexicon already holds) is
# one of the other lexicons skipped by rule.
class BdbFullTest < Minitest::Test
  include StoreTestDB
  include SefariaLexiconChecks

  def lexicon_adapter_class = Nabu::Adapters::BdbFull
  def lexicon_source = "bdb-full"
  def lexicon_entry_ids = %w[BDB00001 BDB00002 BDB00018 BDB00201 BDB00567 BDB05717]
  def lexicon_language = "hbo"
  def lexicon_license_class = "open"

  # Never the OSHB outline's shelf slug: two shelves, two sets of entries.
  def test_the_full_text_shelf_never_takes_the_outline_slug
    refute_equal "bdb", lexicon_document.slug
    assert_includes Nabu::Adapters::HebrewLexicon::DICTIONARIES.keys, "bdb"
    assert_match(/1 BDB Augmented Strong entry: skipped by rule/,
                 lexicon_adapter_class.new.discovery_skips(lexicon_workdir).notes.join("\n"))
  end

  def test_an_article_renders_head_stems_and_concordance_lines
    desire = lexicon_entry("BDB00201")
    assert_equal "אָוָה", desire.headword
    assert_equal "אוה", desire.headword_folded
    assert_equal "vb. incline, desire (cf. Stem 2).", desire.gloss
    lines = desire.body.lines(chomp: true)
    assert_equal ["I. אָוָה", "vb. incline, desire (cf. Stem 2).", "Pi."], lines.first(3)
    assert lines[3].start_with?("Pf. אִוָּה ψ 132:13; אִוְּתָה Mi 7:1 +, etc.;")
    assert_equal "Strong 183, 184 · GK 203, 204 · TWOT 40, 41", lines.last
  end

  # A root entry that is only its etymological note (II. אבה: "perhaps …
  # existence & meaning wholly dub."): the gloss was the note cut open at
  # its first citation; mended from the body it is nil, never a cut note.
  def test_a_root_entry_that_is_only_its_note_has_no_gloss
    root = lexicon_entry("BDB00018")
    assert root.body.lines[1].start_with?("(perhaps at least formally justified as stem of")
    assert_nil root.gloss
    lexicon_document.entries.each do |entry|
      refute Nabu::Query::GlossMend.cut_note?(entry.gloss), "#{entry.entry_id} keeps a cut note as its gloss"
    end
  end

  # A homograph's superscript numeral (אַלּוּף²) is display, not key: the
  # entry is found by the word (BDB's father, אָב², missed define אב).
  def test_a_superscript_homograph_numeral_drops_out_of_the_fold
    chief = lexicon_entry("BDB00567")
    assert_equal "אַלּוּף²", chief.headword
    assert_equal "אלוף", chief.headword_folded
  end

  # Tanakh refs → the held Masoretic text (oshb) at verse grain.
  def test_tanakh_refs_become_citations_onto_the_held_oshb_text
    rows = lexicon_entry("BDB00201").citations
    assert_equal({ urn_raw: "Psalms 132:13", cts_work: "urn:nabu:oshb:ps", citation: "132.13", label: "Psalms 132:13" },
                 rows.first.to_h)
    assert_equal "urn:nabu:oshb:1sam", rows.find { |row| row.urn_raw == "I Samuel 2:16" }.cts_work
    assert_equal rows.map(&:urn_raw).uniq, rows.map(&:urn_raw), "one row per ref"
  end

  def test_a_chapter_ref_cites_the_book_at_document_grain
    chapter = lexicon_entry("BDB00567").citations.find { |row| row.urn_raw.match?(/\AGenesis \d+\z/) }
    refute_nil chapter
    assert_equal "urn:nabu:oshb:gen", chapter.cts_work
    assert_nil chapter.citation
  end

  def test_internal_refs_are_crossrefs_and_strong_numbers_point_at_the_oshb_strongs_shelf
    father = lexicon_entry("BDB00002")
    assert_empty father.citations
    see, *strong = father.crossrefs
    assert_equal({ kind: "see", label: "II. אבה", target: "אבה", target_folded: "אבה", target_id: nil,
                   to_dictionary: nil }, see.to_h)
    assert_equal([%w[1 hebrew-lexicon], %w[25 hebrew-lexicon]], strong.map { |row| [row.target_id, row.to_dictionary] })
  end

  # hbo is NFC-exempt: Masoretic pointing that NFC would reorder stays
  # byte-verbatim in the display text; the search key is NFC.
  def test_pointed_text_that_is_not_nfc_stable_stays_verbatim
    suck = lexicon_entry("BDB05717")
    refute suck.body.unicode_normalized?(:nfc), "the specimen carries non-NFC pointing"
    words = fixture_raw("BDB05717").dig("content", "senses").to_s.scan(/\p{Hebrew}[\p{Hebrew}\p{M}]*/)
    non_nfc = words.reject { |word| word.unicode_normalized?(:nfc) }
    refute_empty non_nfc
    non_nfc.each { |word| assert_includes suck.body, word, "kept byte-verbatim" }
    assert suck.headword_folded.unicode_normalized?(:nfc)
  end
end
