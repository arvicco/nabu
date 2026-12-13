# frozen_string_literal: true

require "test_helper"

# Krupnik & Silbermann's Dictionary of the Talmud on the SefariaLexicon
# base. The sefaria-lexicons module fixture holds 7 of its entry documents
# in dump order (the abbreviation אא״א; אֶבְגִינוֹס with an alternative
# headword; the name אבדוקים whose content is bare HTML; the verb בְּסַם
# with two stems; בָּתַר with its equivalent; אָפָר with a Mishnah ref; דָּת,
# flagged biblical),
# verbatim bytes.
class KrupnikTest < Minitest::Test
  include StoreTestDB
  include SefariaLexiconChecks

  def lexicon_adapter_class = Nabu::Adapters::Krupnik
  def lexicon_source = "krupnik"
  def lexicon_entry_ids = %w[KRU00001 KRU00027 KRU00033 KRU03036 KRU03478 KRU01819 KRU05571]
  def lexicon_language = "heb"
  def lexicon_license_class = "open"

  # The head line carries the grammar labels and the alternative headword;
  # the sense line the Hebrew definition, then the English | German
  # equivalents and the quotation as printed.
  def test_head_line_and_sense_render_as_printed
    noble = lexicon_entry("KRU00027")
    assert_equal ["אֶבְגִינוֹס (אֶבְגִינָס)",
                  "מיוחס of noble descent | von edler Abkunft ריש קה״ר: מלך בן מלך וכו׳ אבגינוס בן אבגינוס; " \
                  "ילק׳ שמואל קס״ה: אבגינוס בן אבגינס."], noble.body.lines(chomp: true)
    assert_equal "מיוחס", noble.gloss
    meadow = lexicon_entry("KRU01819")
    assert_equal "אָפָר ז׳", meadow.body.lines(chomp: true).first
    assert_equal([["Mishnah Beitzah 5:7", nil]], meadow.citations.map { |row| [row.urn_raw, row.cts_work] })
  end

  # An entry whose content is bare HTML renders it as its one sense line.
  def test_bare_html_content_is_the_sense_line
    name = lexicon_entry("KRU00033")
    assert_equal ["אבדוקים ז׳ שם איש",
                  "a man’s name | männlicher Name ירוש׳ מגי׳ פ״ג ע״ד ע״א: כבר פייסנו לשלשה ליטירין וכו׳ אבדוקים וכו׳."],
                 name.body.lines(chomp: true)
    assert_equal ["Jerusalem Talmud Megillah 3:2:6"], name.citations.map(&:urn_raw)
    assert_equal "a man’s name | männlicher Name ירוש׳ מגי׳ פ״ג ע״ד ע״א: כבר פייסנו לשלשה ליטירין וכו׳ אבדוקים וכו׳.",
                 name.gloss
  end

  # A verb's stems (binyans) render one head line each, then their senses.
  def test_a_verb_renders_each_stem_and_its_senses
    sweet = lexicon_entry("KRU03036")
    lines = sweet.body.lines(chomp: true)
    assert_equal "בְּסַם פ״י", lines[0]
    assert_equal "בַּסֵם פַעל,", lines[1]
    assert_equal "1 כנ״ל", lines[2]
    assert_equal "אִיתְבַּסֵם אתפ׳", lines[5]
    assert_equal 9, lines.size
    assert_equal ["Aramaic Targum to Psalms 119:122", "Aramaic Targum to Job 21:20", "Onkelos Genesis 50:3",
                  "Megillah 7b:7"], sweet.citations.map(&:urn_raw)
    assert(sweet.citations.none?(&:cts_work), "Targum and Talmud refs are kept without a work key")
    assert_equal "כנ״ל", sweet.gloss
  end

  # Krupnik's "equals" names an equivalent headword: an equals crossref
  # inside the shelf.
  def test_equals_is_a_crossref_within_the_shelf
    after = lexicon_entry("KRU03478")
    assert_equal "בָּתַר תה״פ = בַּאֲתַר", after.body.lines(chomp: true).first
    assert_equal([["equals", "בַּאֲתַר", "באתר", nil]],
                 after.crossrefs.map { |row| [row.kind, row.target, row.target_folded, row.to_dictionary] })
  end

  # Krupnik flags the words the Bible also uses ("biblical": true on 890
  # entries); the flag rides the "flags" annotation by its name, which
  # config/facet_map.yml projects under the period facet. Unflagged
  # entries carry no flag.
  def test_the_biblical_flag_rides_the_flags_annotation
    assert_equal({ "flags" => ["biblical"] }, lexicon_entry("KRU05571").annotations)
    refute lexicon_entry("KRU01819").annotations.key?("flags")
  end
end
