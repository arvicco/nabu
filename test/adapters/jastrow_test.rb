# frozen_string_literal: true

require "test_helper"

# Jastrow's Dictionary of the Targumim, Talmud and Midrash on the
# SefariaLexicon base. Trimmed-real fixture: 5 entry documents of the
# dump's lexicon_entry collection (אֵב "b. h.", אַבָּא I "ch. = h.", אֲבַב "ch.",
# אֲלוּמָּא — Aramaic with pointing NFC would reorder, אֲרוֹמִי "h.") + a
# Halachic Terminology specimen, verbatim bytes.
class JastrowTest < Minitest::Test
  include StoreTestDB
  include SefariaLexiconChecks

  def lexicon_adapter_class = Nabu::Adapters::Jastrow
  def lexicon_source = "jastrow"
  def lexicon_shelf = "jastrow"
  def lexicon_entry_ids = %w[A00016 A00017 A00025 A01814 A03033]
  def lexicon_language = "heb"
  def lexicon_license_class = "open"
  def lexicon_foreign = "Halachic Terminology"

  # "ch." opens an Aramaic entry: arc, recorded as the language
  # annotation; Hebrew-labelled and unlabelled entries stay heb.
  def test_the_ch_label_marks_an_aramaic_entry
    languages = lexicon_document.to_h { |entry| [entry.entry_id, entry.language] }
    assert_equal({ "A00016" => "heb", "A00017" => "arc", "A00025" => "arc", "A01814" => "arc", "A03033" => "heb" },
                 languages)
    assert_equal({ "language" => "arc", "labels" => ["ch. = h."] }, lexicon_entry("A00017").annotations)
    assert_equal({ "labels" => ["b. h."] }, lexicon_entry("A00016").annotations)
    assert_equal({ "labels" => ["h."] }, lexicon_entry("A03033").annotations)
  end

  # The homograph numeral displays and drops out of the fold; the gloss
  # is Jastrow's first italic run.
  def test_a_homograph_folds_without_its_numeral_and_glosses_from_the_italics
    father = lexicon_entry("A00017")
    assert_equal "אַבָּא I", father.headword
    assert_equal "אבא", father.headword_folded
    assert_equal "my father", father.gloss
    assert_equal "אַבָּא I (אָב) pl. אֲבָהָן, אֲבָהָתָא ch. = h. אָב II", father.body.lines(chomp: true).first
  end

  # arc text is byte-verbatim: pointing NFC would reorder survives.
  def test_aramaic_entry_text_that_is_not_nfc_stable_stays_verbatim
    sheaf = lexicon_entry("A01814")
    refute sheaf.body.unicode_normalized?(:nfc), "the specimen carries non-NFC pointing"
    raw = File.open(File.join(lexicon_fixtures, "lexicon_entry.bson"), "rb") do |io|
      Nabu::BsonReader.each_document(io).find { |document| document["rid"] == "A01814" }
    end
    plural = raw.fetch("plural_form").first
    refute plural.unicode_normalized?(:nfc)
    assert_includes sheaf.body, plural, "kept byte-verbatim"
    assert sheaf.headword_folded.unicode_normalized?(:nfc)
  end

  # Talmud and Targum refs keep their ref with no work key (held per
  # version on the sefaria shelves); links into Jastrow are crossrefs,
  # the language label's link included.
  def test_rabbinic_refs_stay_rows_and_jastrow_links_are_crossrefs
    rows = lexicon_entry("A00017").citations.to_h { |row| [row.urn_raw, row] }
    assert_nil rows.fetch("Berakhot 10a:31").cts_work
    assert_nil rows.fetch("Onkelos Genesis 41:43").cts_work
    assert_equal %w[urn:nabu:oshb:esth 7.10], [rows.fetch("Esther 7:10").cts_work, rows.fetch("Esther 7:10").citation]
    label_link = lexicon_entry("A01814").crossrefs.find { |row| row.label == "next w." }
    refute_nil label_link
    assert_equal "אלומה", label_link.target_folded
    assert_nil label_link.to_dictionary
  end
end
