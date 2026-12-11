# frozen_string_literal: true

require "test_helper"

# The belgu-html reading over real find pages of the Belgü offline site
# (local/fixtures/belgu/ — the editions' terms are not open, so the bytes
# stay out of git and every case SKIPs when they are absent on a public
# clone). Fixture ground truth: local/fixtures/belgu/README.md.
class BelguHtmlParserTest < Minitest::Test
  PAGES = File.join(Nabu::TestSupport.local_fixtures("belgu"), "canonical", "en", "f")

  def page(find)
    skip "belgu local fixtures absent (bytes live in local/fixtures/, never in git)" unless
      Nabu::TestSupport.local_fixtures?("belgu")
    Nabu::Adapters::BelguHtmlParser.new.page(File.read(File.join(PAGES, find, "index.html")), label: find)
  end

  def line(page, key, row)
    page.lines.find { |l| l.ed == key && l.row == row } || flunk("no #{key} line in row #{row}")
  end

  def test_the_header_fields_take_the_original_where_the_page_shows_machine_english
    uyuk = page("tb-488")
    assert_equal "Uyk-Arjan", uyuk.name
    refute uyuk.name_machine
    fields = uyuk.fields.to_h { |f| [f.label, f.value] }
    assert_equal ["Yenisei", "8th–9th c.", "Arzhan / Köktön, Uyuk valley", "E-2"],
                 fields.values_at("Region", "Date", "Place", "Siglum")
    assert_equal "Taş anıt, geyik taşı", fields["Material"], "the catalogue's Turkish, not the machine English"
    assert_equal "Uyuk Arzhan", fields["Uppsala"], "the Uppsala record's title (the header links none here)"
    shelf = page("tb-170").fields.find { |f| f.label == "British Library" }
    assert_equal ["Or.8212/161", "http://idp.bbaw.de/database/oo_loader.a4d?pm=Or.8212/161;img=1"],
                 [shelf.value, shelf.href]
    assert page("tb-16").name_machine, "an English name the site translated by machine"
  end

  def test_the_edition_key_carries_label_and_credit_per_siglum
    eds = page("tb-488").editions
    assert_equal ["Baz05", "Kár23", "TBYK III/1"], eds.map(&:sig)
    assert_equal "Károly 2023", eds[1].label
    assert_match(/A Database of Turkic Runiform Inscriptions/, eds[1].credit)
  end

  def test_a_row_yields_one_line_per_edition_runic_and_transcription_apart
    uyuk = page("tb-488")
    karoly = line(uyuk, "u1", 7)
    assert_equal "𐰼𐱃𐰃𐰢:𐰴𐱁𐰴𐱈:𐰋𐰤", karoly.runic
    assert_equal "är atïm ...[1] bän", karoly.transcription
    assert karoly.low_confidence, "p.rune--dim: the Uppsala line mapped at low confidence"
    catalogue = line(uyuk, "t1", 7)
    assert_nil catalogue.runic, "the catalogue prints no runic for this line"
    assert_equal "Er atïm Qïşaqlïq b(e)n", catalogue.transcription
    assert_equal "Uyk-Arjan (е-2)", line(uyuk, "b", 3).section, "the face heading applies to the rows after it"
  end

  def test_unencoded_signs_become_the_placeholder_and_the_diamond_line_keeps_its_font_keys
    elbazhy = page("tb-547")
    first = line(elbazhy, "t1", 1)
    assert_equal "𐱅𐰭𐰼𐰃:𐰅𐰠𐰢⬚𐰀:𐰌𐰃𐱀:𐰘𐰏𐰼𐰢𐰃𐰖𐱀𐰢𐰓𐰀…", first.runic
    assert_equal ["k"], first.unencoded
    assert_equal [1, 2], [line(elbazhy, "t1", 4).signs_medium, line(elbazhy, "t1", 4).signs_low]
    diamond = line(elbazhy, "b", 58)
    assert_nil diamond.runic, "◇: the site never maps this line to Unicode"
    assert_equal "kYT : uKyb : nim : Cta : idrb", diamond.legacy_keys
    assert_equal "..tašïq : benkü : men : etči berdi", diamond.transcription
  end

  def test_record_ids_split_only_where_a_source_prefix_starts
    vatec = line(page("tb-170"), "v1", 69)
    assert_equal ["vatec:Irk Bitig:Irk 01: 06(r):02"], vatec.records
    assert_equal "tänsi .. män", vatec.transcription
  end

  def test_a_page_without_a_reading_yields_no_lines_and_says_so
    khanangiin = page("tb-16")
    assert_empty khanangiin.lines
    assert_match(/publishes no reading/, khanangiin.note)
  end
end
