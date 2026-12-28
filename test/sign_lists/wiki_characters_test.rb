# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# SignLists::WikiCharacters: the Character pages of the Raetic (TIR) and
# Lepontic (LexLep) wikis as sign-list entries — the letter's name, the
# sound it writes, its place in the editors' alphabet order and its Old
# Italic character — from the trimmed real page envelopes in
# test/fixtures/tir-characters and test/fixtures/lexlep-characters.
module SignLists
  class WikiCharactersTest < Minitest::Test
    UCD = File.expand_path("../fixtures/ucd/UnicodeData.txt", __dir__)
    Reader = Nabu::SignLists::WikiCharacters

    def entries(reader, ucd: Nabu::Ucd.load(UCD))
      Dir.mktmpdir do |dir|
        FileUtils.cp_r(Nabu::TestSupport.fixtures(reader.list), File.join(dir, reader.list))
        reader.entries(dir, ucd: ucd).to_h { |entry| [entry.number, entry] }
      end
    end

    def test_a_raetic_letter_carries_its_name_sound_place_and_old_italic_character
      alpha = entries(Reader::Tir).fetch("A")
      assert_equal "alpha", alpha.name
      assert_equal "/a/", alpha.value
      assert_equal 0x10300, alpha.codepoint
      assert_equal "Raetic (North Italic alphabets)", alpha.script
      fields = alpha.fields.to_h
      assert_equal "1", fields.fetch("place in the alphabet order")
      assert_equal "https://tir.univie.ac.at/wiki/A", fields.fetch("page")
    end

    def test_theta_is_old_italic_the_and_its_doubled_slot_reads_as_one_phoneme
      theta = entries(Reader::Tir).fetch("Θ")
      assert_equal "theta", theta.name
      assert_equal "/t/", theta.value, "{{p||t}} names the phoneme in its second slot"
      assert_equal 0x10308, theta.codepoint
    end

    def test_the_raetic_special_character_and_the_ligatures_stay_unencoded
      all = entries(Reader::Tir)
      assert_equal "/z/", all.fetch("Þ").value
      assert_nil all.fetch("Þ").codepoint, "no Old Italic letter is the Raetic thorn"
      assert_equal "/l/ + syllable structure", all.fetch("Lpunct").value
      assert_nil all.fetch("Lpunct").codepoint
    end

    def test_a_page_without_a_character_block_gives_no_entry_and_a_computed_name_is_not_a_name
      all = entries(Reader::Tir)
      refute all.key?("$"), "the recurring sign of unknown meaning has no {{character}} block"
      assert_nil all.fetch("symbol").name, "a name the wiki computes with a query is not stated"
    end

    def test_a_numeral_is_its_old_italic_numeral
      one = entries(Reader::Tir).fetch("1")
      assert_equal "one", one.name
      assert_equal 0x10320, one.codepoint
    end

    def test_lepontic_pages_give_their_values_and_strip_the_disambiguating_title
      all = entries(Reader::Lexlep)
      assert_equal "1", all.fetch("1").value, "\"1 (character)\" is the numeral 1"
      assert_equal "/ts/, /d/ (?)", all.fetch("Ś").value
      assert_equal "san, sade", all.fetch("Ś").name
      assert_equal "/χ/, /g/", all.fetch("Ψ").value
      assert_equal "chi", all.fetch("Ψ").name
      assert_equal "/ks/, 10", all.fetch("X").value
      assert_equal "word border", all.fetch("separator").value
      assert_equal "https://lexlep.univie.ac.at/wiki/1_(character)", all.fetch("1").fields.to_h.fetch("page")
    end

    def test_a_tree_without_the_pages_gives_nothing
      Dir.mktmpdir { |dir| assert_empty Reader::Lexlep.entries(dir) }
    end
  end
end
