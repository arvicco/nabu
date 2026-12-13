# frozen_string_literal: true

require "test_helper"

# Jastrow's Dictionary of the Targumim, Talmud and Midrash on the
# SefariaLexicon base. The sefaria-lexicons module fixture holds its 6
# entry documents (אֵב "b. h.", אַבָּא I "ch. = h.", אֲבַב "ch.", אֲלוּמָּא —
# Aramaic with pointing NFC would reorder, אֲרוֹמִי "h.", בִּית — a link its
# gershayim truncates, whole in the refs list), verbatim bytes; its
# Halachic Terminology specimen is skipped by rule.
class JastrowTest < Minitest::Test
  include StoreTestDB
  include SefariaLexiconChecks

  def lexicon_adapter_class = Nabu::Adapters::Jastrow
  def lexicon_source = "jastrow"
  def lexicon_entry_ids = %w[A00016 A00017 A00025 A01814 A03033 B00752]
  def lexicon_language = "heb"
  def lexicon_license_class = "open"

  # "ch." opens an Aramaic entry: arc, recorded as the language
  # annotation; Hebrew-labelled and unlabelled entries stay heb.
  def test_the_ch_label_marks_an_aramaic_entry
    languages = lexicon_document.to_h { |entry| [entry.entry_id, entry.language] }
    assert_equal({ "A00016" => "heb", "A00017" => "arc", "A00025" => "arc", "A01814" => "arc", "A03033" => "heb",
                   "B00752" => "heb" },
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
    plural = fixture_raw("A01814").fetch("plural_form").first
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

  # A headword with gershayim (בי"ת) breaks the HTML attribute that names
  # it: the link's data-ref ends at the inner quote ("Jastrow, בי"). The
  # entry's refs list carries the whole ref, so the crossref comes from
  # there, and the truncated link mints none.
  def test_a_refs_list_crossref_replaces_the_link_its_gershayim_truncated
    crossrefs = lexicon_entry("B00752").crossrefs.map { |row| [row.label, row.target, row.to_dictionary] }
    assert_includes crossrefs, ["בי\"ת", "בי\"ת", nil]
    refute(crossrefs.any? { |_label, target, _| target == "בי" }, crossrefs.inspect)
    assert_includes crossrefs, ["בּוּת", "בּוּת", nil], "whole links keep their crossrefs"
  end
end
