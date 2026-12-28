# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# Query::SignListFacts on the sign card: what the held sign lists say about
# a sign — its number, name, value and corpus count in each list, a Linear
# A sign's Linear B counterpart resolved to its sign, and the sources line
# naming the list every fact came from — and the lookup by a list's
# number (the sign-number lens for an encoded sign, the sign-list lens for
# one Unicode does not encode).
module Query
  class SignListFactsTest < Minitest::Test
    include StoreTestDB

    UCD_DIR = File.expand_path("../fixtures/ucd", __dir__)

    def setup
      @ucd = Nabu::Ucd.load(File.join(UCD_DIR, "UnicodeData.txt"))
      @catalog = store_test_db
      Dir.mktmpdir do |dir|
        FileUtils.mkdir_p(File.join(dir, "sigla"))
        FileUtils.cp(File.join(Nabu::TestSupport.fixtures("sigla"), "database.js"), File.join(dir, "sigla"))
        %w[tir-characters lexlep-characters].each do |slug|
          FileUtils.cp_r(Nabu::TestSupport.fixtures(slug), File.join(dir, slug))
        end
        Nabu::Store::SignLists.rebuild!(catalog: @catalog, canonical_dir: dir, ucd: @ucd)
      end
    end

    def card(glyph)
      Nabu::Query::UnicodeCard.new(ucd: @ucd, catalog: @catalog).run(glyph).card
    end

    def lookup(input)
      sources = Nabu::Query::SignLookup::Sources.new(catalog: @catalog, ucd: @ucd)
      Nabu::Query::SignLookup.new(sources).run(input)
    end

    def test_the_linear_a_card_carries_the_sigla_entry_with_its_linear_b_counterpart
      facts = card("𐘀").sign_lists
      assert_equal ["sigla"], facts.map(&:list)
      da = facts.first
      assert_equal "AB01", da.number
      assert_equal "da", da.value
      assert_equal 4, da.attestations
      assert_equal "𐀅", da.counterpart.glyph, "AB01 is Linear B B001 DA"
      assert_equal "U+10005", da.counterpart.codepoint
      assert_match(/SigLA/, da.source)
    end

    def test_the_card_lines_name_the_list_every_fact_comes_from
      lines = Nabu::Query::SignListFacts.text_lines(card("𐘀").sign_lists)
      assert_includes lines, "  Linear A — AB01 · da (sigla)"
      assert_includes lines, "    Linear B counterpart: 𐀅 U+10005 LINEAR B SYLLABLE B001 DA"
      assert_includes lines, "    attested: 4 times in the list's corpus"
      assert_match(/\Asources: sigla — SigLA — the Linear A sign list/, lines.last)
    end

    def test_an_old_italic_letter_carries_both_wikis_with_their_sources
      facts = card("𐌀").sign_lists
      assert_equal %w[lexlep-characters tir-characters], facts.map(&:list)
      assert(facts.all? { |fact| fact.name == "alpha" && fact.value.start_with?("/a/") })
      line = Nabu::Query::SignListFacts.text_lines(facts).last
      assert_match(/Lexicon Leponticum/, line)
      assert_match(/Thesaurus Inscriptionum Raeticarum/, line)
    end

    def test_a_sign_no_list_holds_has_no_sign_list_facts
      assert_empty card("𐤀").sign_lists
    end

    def test_the_machine_shape_carries_the_facts
      payload = Nabu::Query::UnicodeCard.json_payload(Nabu::Query::UnicodeCard.new(ucd: @ucd, catalog: @catalog)
                                                                       .run("𐘀"))
      row = payload.dig("unicode", "sign_lists", 0)
      assert_equal "AB01", row.fetch("number")
      assert_equal "𐀅", row.dig("counterpart", "glyph")
    end

    def test_a_linear_a_number_opens_the_card_by_its_gorila_number
      group = lookup("A301").groups.find { |g| g.label == "GORILA number A301" }
      refute_nil group, "A301 is a Linear A sign's GORILA number"
      assert_equal "A301", group.result.card.sign_lists.first.number
      assert(lookup("AB01").groups.any? { |g| g.label == "GORILA number AB001" }, "SigLA's own padding reaches AB001")
    end

    def test_a_number_unicode_does_not_encode_answers_from_the_list
      group = lookup("A1000").groups.find { |g| g.lens == "sign-list" }
      refute_nil group
      assert_equal "SUS+SI+RE", group.result.first.name
      assert_equal "sign-list", group.payload.fetch("kind")
      lines = Nabu::Query::SignListLens.text_lines(group)
      assert_includes lines, "    composed of: *85 + *41 + *27"
      assert_nil(lookup("A301").groups.find { |g| g.lens == "sign-list" }, "an encoded sign is the card's")
    end

    def test_without_the_table_nothing_is_said
      assert_empty Nabu::Query::SignListFacts.new(catalog: nil).for_codepoint(0x10600)
    end
  end
end
