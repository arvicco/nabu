# frozen_string_literal: true

require "test_helper"

module Adapters
  # The HIS TEI dialect (Henrik Ibsens skrifter) — read from the real
  # trimmed files in test/fixtures/ibsen-skrifter/Corpus.zip.
  class HisTeiParserTest < Minitest::Test
    P = Nabu::Adapters::HisTeiParser
    ZIP = File.expand_path("../fixtures/ibsen-skrifter/Corpus.zip", __dir__)

    def member(name)
      @zip ||= Nabu::Adapters::SourceRead.zip_file(ZIP)
      entry = @zip.entries.find { |e| e.name == name } || flunk("#{name} missing")
      P.load(Nabu::Adapters::SourceRead.utf8_member(@zip, entry, label: ZIP), label: name)
    end

    def letters = @letters ||= member("Corpus/Letters/B1844-1871ht.xml")
    def poems = @poems ||= member("Corpus/Poems/Diktht.xml")

    def test_written_years_expand_the_short_second_year
      assert_equal [1864, 1865], P.text_years("[1864/65]")
      assert_equal [1850], P.text_years("Senest 26. september 1850")
      assert_equal [1898, 1902], P.text_years("1898-1902")
      assert_equal [], P.text_years("Udatert")
    end

    def test_a_malformed_file_is_a_parse_error
      assert_raises(Nabu::ParseError) { P.load("<TEI><text>", label: "broken.xml") }
    end

    def test_letters_are_the_group_texts_keyed_by_corresp
      assert_equal %w[B18440520PL B18441006HSte B18450801AWE B184508JSte Budat1850-51CE],
                   P.letters(letters).map(&:id)
      assert(P.letters(letters).all? { |l| l.xml_lang == "da-no" })
    end

    def test_letter_info_reads_the_header_letterinfo
      info = P.letter_info(letters).fetch("Budat1850-51CE")
      assert_equal ["CLARA EBBELL"], info["recipients"]
      assert_equal "1850-12-25", info["date_not_before"]
      assert_equal "1851-01-31", info["date_not_after"]
      assert_equal "[Nyttår 1850/51]", info["date_text"]
      assert_equal "GRIMSTAD", info["place"]
      assert_equal "plGri", info["place_ref"]
    end

    def test_supplied_letters_stay_and_gaps_go
      letter = P.letters(letters).find { |l| l.id == "B184508JSte" }
      blocks = P.blocks(letter.node)
      assert_equal "Grømstad, den", blocks.first.text, "the editors' gap mints nothing"
      assert(blocks.any? { |b| b.text.include?("han har nemlig været ude paa Tour") })
    end

    def test_poems_fold_serial_instalments_and_know_their_collection
      units = P.poems(poems)
      assert_equal %w[BlaDigt8191Resignation BlaDigtftResignation DSvanen DEnLoeverdagsafHardanger
                      DiSpillemaend], units.map(&:id)
      serial = units.find { |u| u.id == "DEnLoeverdagsafHardanger" }
      assert_equal 2, serial.divs.size
      assert_equal "D1850-71ht", serial.collection["xml:id"]
      assert_equal "Diht", units.last.collection["xml:id"]
      assert_equal 0, P.unkeyed_poems(poems)
    end

    def test_witnesses_key_by_id_prefix_and_by_manuscript_item
      assert_equal(["DSvanen_Andhr"], P.witnesses(poems, "DSvanen").map { |w| w["xml:id"] })
      manuscript = P.witnesses(poems, "BlaDigt8191Resignation")
      assert_equal(["BlaDigt8191"], manuscript.map { |w| w["xml:id"] })
      assert_equal [[], [1850]], P.witness_years(manuscript.first)
    end

    def test_contents_label_and_apparatus_divs
      collection = P.poems(poems).find { |u| u.id == "DSvanen" }.collection
      assert_equal "Svanen [1851]", P.contents_label(collection, "DSvanen")
      texts = P.blocks(collection).map(&:text)
      refute_includes texts, "Innhold", "the contents table is the editors' apparatus"
      registers = P.blocks(poems.at_xpath("/t:TEI/t:text/t:back", P::NS))
      assert_empty registers, "the title and first-line registers are apparatus"
    end
  end
end
