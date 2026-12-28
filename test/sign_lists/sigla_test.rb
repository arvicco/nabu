# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# SignLists::SiglaSigns: the SigLA sign list read from the held database.js
# (its `signs` payload, byte-verbatim in the fixture) — every Linear A sign
# with its GORILA number, value, logogram name, variants, composition, the
# Unicode sign it is encoded at, its Linear B counterpart and how often the
# file's inscriptions attest it (the fixture's seven).
module SignLists
  class SiglaTest < Minitest::Test
    UCD = File.expand_path("../fixtures/ucd/UnicodeData.txt", __dir__)

    def entries(ucd: Nabu::Ucd.load(UCD))
      Dir.mktmpdir do |dir|
        FileUtils.mkdir_p(File.join(dir, "sigla"))
        FileUtils.cp(File.join(Nabu::TestSupport.fixtures("sigla"), "database.js"), File.join(dir, "sigla"))
        Nabu::SignLists::SiglaSigns.entries(dir, ucd: ucd).to_h { |entry| [entry.number, entry] }
      end
    end

    def test_every_sign_of_the_list_is_read
      all = entries
      assert_equal 376, all.size
      assert_equal %w[AB01 AB02 AB03], all.keys.first(3)
      assert(all.values.all? { |entry| entry.list == "sigla" && entry.script == "Linear A" })
    end

    def test_a_syllabogram_carries_its_value_its_linear_b_counterpart_and_its_unicode_sign
      da = entries.fetch("AB01")
      assert_equal "da", da.value
      assert_equal 0x10600, da.codepoint
      fields = da.fields.to_h
      assert_equal "B001", fields.fetch("Linear B counterpart")
      assert_equal "PH 31a/17", fields.fetch("drawing from")
      assert_equal 4, da.attestations, "AB01 is read four times in the fixture's seven inscriptions"
    end

    def test_a_logogram_carries_its_latin_name_and_its_variants
      qi = entries.fetch("AB21")
      assert_equal "qi", qi.value
      assert_equal "OVIS", qi.name
      assert_equal "f · m", qi.fields.to_h.fetch("variants")
      assert_nil entries.fetch("AB22").value, "CAP has no phonetic value"
    end

    def test_an_a_series_sign_has_no_linear_b_counterpart
      sign = entries.fetch("A301")
      assert_equal 0x10655, sign.codepoint
      refute sign.fields.to_h.key?("Linear B counterpart")
    end

    def test_a_composite_sign_states_what_it_is_composed_of
      assert_equal "*01 + *27 + *09", entries.fetch("A502").fields.to_h.fetch("composed of")
      assert_equal 0x106B4, entries.fetch("A502").codepoint
      note = entries.fetch("A1000").fields.to_h.fetch("note")
      assert_match(/unnamed in the corpus/, note)
    end

    def test_a_fraction_sign_meets_its_unicode_name_with_the_letter_after_the_number
      assert_equal 0x10740, entries.fetch("A701").codepoint
    end

    def test_the_abstract_number_sign_has_no_name_and_no_code_point
      sign = entries.fetch("N800")
      assert_nil sign.name, "num is the marker of the number sign, not a name"
      assert_nil sign.codepoint
    end

    def test_without_the_character_database_no_code_point_is_given
      assert_nil entries(ucd: nil).fetch("AB01").codepoint
    end

    def test_a_tree_without_the_file_gives_nothing
      Dir.mktmpdir { |dir| assert_empty Nabu::SignLists::SiglaSigns.entries(dir) }
    end

    def test_numbers_fold_for_lookup
      assert_equal "AB8", Nabu::SignLists.number_key("ab08")
      assert_equal "AB8", Nabu::SignLists.number_key("AB008")
      assert_equal "A301", Nabu::SignLists.number_key("A301")
    end
  end
end
