# frozen_string_literal: true

require "test_helper"

# Eliezer Ben-Yehuda's Dictionary of Ancient and Modern Hebrew on the
# SefariaLexicon base. The sefaria-lexicons module fixture holds 4 of its
# entry documents (the abbreviations א"א and ק"ש — the second's pointing
# not NFC-stable; אַסִּיר with a footnote and a link to אָסִיר; מוֹרֶה I whose
# footnotes link two more entries), verbatim bytes.
class BenYehudaDictionaryTest < Minitest::Test
  include StoreTestDB
  include SefariaLexiconChecks

  def lexicon_adapter_class = Nabu::Adapters::BenYehudaDictionary
  def lexicon_source = "ben-yehuda-dictionary"
  def lexicon_entry_ids = %w[BY-00002 BY-00997 BY-10030 BY-18292]
  def lexicon_language = "heb"
  def lexicon_license_class = "open"
  def lexicon_wired? = false

  # The entry's paragraphs are its body; heb is not NFC-exempt, so the
  # text is NFC even where upstream's pointing is not.
  def test_the_paragraphs_render_and_the_text_is_nfc
    abbreviation = lexicon_entry("BY-18292")
    raw = fixture_raw("BY-18292").dig("content", "definition", 0)
    refute raw.unicode_normalized?(:nfc)
    assert_equal ["ק\"ש", Nabu::Normalize.nfc("ר\"ת: קְרִיאַת שְׁמַע, קַדִּישׁ שָׁלֵם.")],
                 abbreviation.body.lines(chomp: true)
    assert_equal "ר\"ת: אדוני אבי, אי אפשר, אין אומרים, אשת איש.", lexicon_entry("BY-00002").gloss
  end

  # A footnote leaves its marker in the line and follows the paragraph as
  # its own numbered line; links inside footnotes are crossrefs too.
  def test_footnotes_follow_the_paragraph_and_links_stay_in_the_shelf
    captive = lexicon_entry("BY-00997")
    lines = captive.body.lines(chomp: true)
    assert_equal 3, lines.size
    assert_includes lines[1], "קבורה אסירך[1] הוא ואם ימס"
    assert_equal "[1] ואולי צריך לקרוא אֲסִירך.", lines[2]
    assert_equal([["אָסִיר", "אסיר", nil]], captive.crossrefs.map do |row|
      [row.target, row.target_folded, row.to_dictionary]
    end)
    assert_empty captive.citations

    rain = lexicon_entry("BY-10030")
    assert_equal "מורה", rain.headword_folded
    assert_equal ["[2] עי' הערה לערך יוֹרֶה.",
                  "[3] קצת הקדמונים פרשו במשמ' ב. מוֹרה, וקצתם אמרו שהוא שם מקום, והחדשים פרשו במשמ' מטר היורה, " \
                  "עפ\"י ההקבלה עם מעין ישיתוהו שלפניו, ואולי צריך לקרא ברֵכות במקום ברָכות."],
                 rain.body.lines(chomp: true).last(2)
    assert_equal([%w[יוֹרֶה יורה], ["מוֹרֶה I", "מורה"]], rain.crossrefs.map { |row| [row.target, row.target_folded] })
    # the gloss drops the markers (upstream's no-break space kept verbatim)
    assert rain.gloss.start_with?("ש\"ז, — כמו יוֹרֶה:"), rain.gloss
  end
end
