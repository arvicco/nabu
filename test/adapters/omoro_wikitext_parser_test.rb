# frozen_string_literal: true

require "test_helper"

module Adapters
  # The Omoro Sōshi book-page reader, on the real fixture pages and on
  # verbatim line cuts of real pages the fixtures do not carry (第十二,
  # retrieved 2026-12-26, revid 765535).
  class OmoroWikitextParserTest < Minitest::Test
    FIXTURES = Nabu::TestSupport.fixtures("omoro-soshi")

    def page(pageid)
      wikitext = JSON.parse(File.read(File.join(FIXTURES, "pages", "#{pageid}.json"))).fetch("wikitext")
      Nabu::Adapters::OmoroWikitextParser.new.parse(wikitext)
    end

    # The 第十二 page's header lines and a verbatim run of its body lines.
    def book12(body)
      wikitext = "<div style=\"font-family:MS PGothic;\">\n{{header\n | title = [[おもろさうし]]\n}}\n" \
                 "いろ〳〵のあすびおもろ御さうし 天啓三年癸亥三月七日 第十二\n\n#{body}\n\n" \
                 "[[Category:うちなーぐち]]\n</div>"
      Nabu::Adapters::OmoroWikitextParser.new.parse(wikitext)
    end

    def test_a_wrapped_paragraph_joins_as_keyed
      song = book12("==おしかけが節==\n12-726（75）\n\n一聞得大君ぎや／京の内は　押し開けて／雲子精／按司添いに　" \
                    "みおやせ／又鳴響む国添\nいが／もちろ内は　押し開けて\n\n一きこゑ大きみきや／けおのうちは　" \
                    "おしあけて").last
      assert_equal "一聞得大君ぎや／京の内は　押し開けて／雲子精／按司添いに　みおやせ／又鳴響む国添いが／" \
                   "もちろ内は　押し開けて", song.reading
      assert_equal "一きこゑ大きみきや／けおのうちは　おしあけて", song.text
      assert_equal [12, 726, 75, "おしかけが節"], [song.book, song.number, song.in_book, song.melody]
    end

    def test_a_song_without_the_leading_mark_is_still_a_song
      song = book12("==おやみかまが節==\n12-701（50）\n\n久米のこいしのが／百浦こいしのが\n\n" \
                    "くめのこいしのか／もゝうらこいしのか\n\n== ==\n12-702（51）\n\n一君よしぎや　やちよこ\n\n" \
                    "一きみよしきや　やちよこ")
      assert_equal %w[くめのこいしのか／もゝうらこいしのか 久米のこいしのが／百浦こいしのが],
                   song[1].to_h.values_at(:text, :reading)
      assert_nil song.last.melody, "a blank melody heading clears the melody"
    end

    def test_number_lines_tolerate_the_keyers_variants
      numbers = page(233_210).select { |line| line.kind == :song }.map(&:number)
      assert_equal (1508..1554).to_a, numbers, "22－1548(41) keyed with a full-width hyphen"
    end

    def test_headings_set_the_section_of_the_songs_after_them
      lines = page(233_210)
      assert_equal :title, lines.first.kind
      assert_equal %w[稲の穂祭之時おもろ 稲の大祭之時おもろ], lines.select { |l| l.kind == :heading }.first(2).map(&:text)
      assert_equal "御冠船之御時おもろ", lines.select { |l| l.kind == :song }.last.section
    end

    def test_the_colophon_table_rows_join_their_cells
      colophon = page(233_210).select { |line| line.kind == :colophon }.map(&:text)
      assert colophon.first.start_with?("首里天尚益王加那しの美世に")
      assert_includes colophon, "幸地親方良象"
      assert_includes colophon, "おもろ主取 宜野湾間切大山村　安仁屋親雲上"
    end
  end
end
