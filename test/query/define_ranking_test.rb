# frozen_string_literal: true

require "test_helper"

module Query
  # Nabu::Query::DefineRanking — the declared order of dictionary entries
  # (config/define_ranking.yml). Rows mirror the live shelf's shapes for
  # the four lookups the rule was written against (μῆνις, aqua, *bogъ,
  # cyning).
  class DefineRankingTest < Minitest::Test
    def ranking = Nabu::Query::DefineRanking.default

    def row(id, slug, headword, entry_id: headword, gloss: nil, language: "grc", key_raw: headword)
      { entry_row_id: id, dictionary_slug: slug, language: language, headword: headword,
        headword_folded: Nabu::Normalize.search_form(headword, language: language),
        entry_id: entry_id, key_raw: key_raw, gloss: gloss }
    end

    # -- the file is the rule -------------------------------------------------

    def test_every_line_of_the_rule_file_carries_a_reason
      data = YAML.safe_load_file(Nabu::Query::DefineRanking::DEFAULT_PATH)
      lines = data.fetch("dictionary_order") + data.fetch("entry_order") + data.fetch("names") +
              data.fetch("supplements") + data.fetch("sense_shelves") + data.fetch("languages").values.flatten
      lines.each { |line| refute line["reason"].to_s.strip.empty?, "no reason on #{line.inspect}" }
    end

    def test_an_unimplemented_key_is_a_load_error
      data = YAML.safe_load_file(Nabu::Query::DefineRanking::DEFAULT_PATH)
      data["entry_order"] << { "key" => "alphabetical", "reason" => "x" }
      error = assert_raises(Nabu::Error) { Nabu::Query::DefineRanking.new(data) }
      assert_match(/alphabetical/, error.message)
    end

    def test_a_line_without_a_reason_is_a_load_error
      data = YAML.safe_load_file(Nabu::Query::DefineRanking::DEFAULT_PATH)
      data["languages"]["grc"] << { "slug" => "new-lexicon" }
      assert_raises(Nabu::Error) { Nabu::Query::DefineRanking.new(data) }
    end

    # The suite pin per language: which dictionary leads.
    LEADS = {
      "grc" => "lsj", "lat" => "lewis-short", "ang" => "bosworth-toller", "san" => "mw",
      "hbo" => "bdb-full", "arc" => "bdb-aramaic", "ara" => "lane", "non" => "cleasby-vigfusson",
      "pli" => "pts-ped", "cop" => "ccl", "egy" => "aed", "sla-pro" => "wiktionary-sla-pro",
      "ine-pro" => "wiktionary-ine-pro", "gem-pro" => "wiktionary-gem-pro"
    }.freeze

    def test_the_standard_dictionary_leads_each_declared_language
      assert_equal LEADS.keys.sort, ranking.languages.sort, "a new language needs its lead pinned here"
      LEADS.each do |language, lead|
        assert_equal lead, ranking.declared(language).first, language
        # and the rank honours it against an alphabetically earlier rival
        rows = [row(1, "aaa-rival", "x", language: language), row(2, lead, "x", language: language)]
        assert_equal lead, ranking.rank(rows, term: "x").first.dictionary_slug, language
      end
    end

    # -- match grades -----------------------------------------------------------

    def test_match_grades_rank_exact_then_case_then_accent_then_fold
      assert_equal 0, Nabu::Query::DefineRanking.match_grade("aqua", "aqua")
      assert_equal 1, Nabu::Query::DefineRanking.match_grade("aqua", "AQUA")
      assert_equal 2, Nabu::Query::DefineRanking.match_grade("aqua", "ăqua")
      assert_equal 2, Nabu::Query::DefineRanking.match_grade("μηνις", "μῆνις")
      assert_equal 3, Nabu::Query::DefineRanking.match_grade("λογοσ", "λόγος")
    end

    # -- the scenarios ----------------------------------------------------------

    # μῆνις: Bailly glosses its two kings by the capitalised name; LSJ leads.
    def test_menis_lsj_leads_and_baillys_names_follow_its_common_noun
      rows = [
        row(1, "bailly", "μῆνις", entry_id: "μῆνις ²", gloss: "Mènis"),
        row(2, "bailly", "μῆνις", entry_id: "μῆνις:1", gloss: "Mènis"),
        row(3, "bailly", "μῆνις", entry_id: "μῆνις:2", gloss: "colère durable, ressentiment"),
        row(4, "lsj", "μῆνις", entry_id: "n67485", gloss: "wrath"),
        row(5, "middle-liddell", "μῆνις", entry_id: "n21156", gloss: "wrath, anger"),
        row(6, "wiktionary-grc", "μήνις", entry_id: "μήνις:noun", gloss: "accusative plural of μῆνῐς"),
        row(7, "wiktionary-grc", "μῆνις", entry_id: "μῆνις:noun", gloss: "rage; wrath")
      ]
      groups = ranking.rank(rows, term: "μῆνις")
      assert_equal %w[lsj middle-liddell bailly wiktionary-grc], groups.map(&:dictionary_slug)
      assert_equal [3, 1, 2], groups[2].rows.map { |r| r[:entry_row_id] }, "the common noun before the names"
      assert_equal [7, 6], groups[3].rows.map { |r| r[:entry_row_id] }, "the exact accent first"
    end

    def test_aqua_lewis_and_short_lead_and_du_cange_follows_georges
      rows = (1..7).map { |n| row(n, "ducange", "AQUA", entry_id: "AQUA#{n}", language: "lat") } +
             [row(8, "georges", "aqua", language: "lat"), row(9, "lewis-short", "ăqua", language: "lat"),
              row(10, "leme-107030", "AQua", language: "lat")]
      assert_equal %w[lewis-short georges ducange leme-107030],
                   ranking.rank(rows, term: "aqua").map(&:dictionary_slug)
    end

    def test_bog_the_god_leads_on_its_descendants_and_the_river_comes_last
      rows = [
        row(1, "wiktionary-sla-pro", "bogъ", entry_id: "bogъ:noun:1", language: "sla-pro"),
        row(2, "wiktionary-sla-pro", "bogъ", entry_id: "bogъ:noun:2", language: "sla-pro"),
        row(3, "wiktionary-sla-pro", "bogъ", entry_id: "bogъ:adj:3", language: "sla-pro"),
        row(4, "wiktionary-sla-pro", "Bogъ", entry_id: "Bogъ:name", language: "sla-pro"),
        row(5, "starling-monget", "bog", language: "xgn-pro")
      ]
      groups = ranking.rank(rows, term: "bogъ", descendants: { 1 => 13, 2 => 39, 3 => 13, 4 => 31 })
      assert_equal %w[wiktionary-sla-pro starling-monget], groups.map(&:dictionary_slug)
      assert_equal([2, 1, 3, 4], groups.first.rows.map { |r| r[:entry_row_id] })
    end

    def test_cyning_supplement_joins_its_main_entry
      rows = [
        row(1, "bosworth-toller", "cyning", entry_id: "7147", gloss: "a king, ruler, emperor", language: "ang"),
        row(2, "bosworth-toller", "cyning", entry_id: "42433", gloss: "Add: , cynig (-eg)", language: "ang")
      ]
      group = ranking.rank(rows, term: "cyning").first
      assert_equal([1], group.rows.map { |r| r[:entry_row_id] })
      assert_equal([2], group.supplements.fetch(1).map { |r| r[:entry_row_id] })
      assert_equal "a king, ruler, emperor", ranking.gloss_row(rows.reverse, term: "cyning")[:gloss]
    end

    def test_a_lone_supplement_stands_as_its_own_entry
      rows = [row(2, "bosworth-toller", "cyning", entry_id: "42433", gloss: "Add: , cynig (-eg)", language: "ang")]
      group = ranking.rank(rows, term: "cyning").first
      assert_equal([2], group.rows.map { |r| r[:entry_row_id] })
      assert_empty group.supplements
    end

    # -- sense shelves (the grouped overview's sense banks) ---------------------

    def test_the_sense_bank_is_declared_and_others_are_not
      assert ranking.sense_shelf?("dcs-senses")
      refute ranking.sense_shelf?("dcs-lexicon")
      refute ranking.sense_shelf?("mw")
    end

    def test_a_sense_shelf_line_without_a_reason_is_a_load_error
      data = YAML.safe_load_file(Nabu::Query::DefineRanking::DEFAULT_PATH)
      data["sense_shelves"] << { "dictionary" => "new-bank" }
      assert_raises(Nabu::Error) { Nabu::Query::DefineRanking.new(data) }
    end

    # Open dictionaries before non-commercial ones where the rule names no
    # standard for the language: the CLI and the assistant's tool share it.
    def test_an_open_dictionary_leads_a_non_commercial_one_the_rule_does_not_order
      nc = row(1, "aaa-nc-lexicon", "kuningaz", language: "xyz").merge(license_class: "nc")
      open = row(2, "zzz-open-lexicon", "kuningaz", language: "xyz").merge(license_class: "attribution")
      assert_equal %w[zzz-open-lexicon aaa-nc-lexicon],
                   ranking.rank([nc, open], term: "kuningaz").map(&:dictionary_slug)
    end

    def test_the_declared_standard_still_leads_whatever_its_licence
      mw = row(1, "mw", "dharma", language: "san").merge(license_class: "nc")
      open = row(2, "wiktionary-sa", "dharma", language: "san").merge(license_class: "attribution")
      assert_equal %w[mw wiktionary-sa], ranking.rank([open, mw], term: "dharma").map(&:dictionary_slug)
    end

    def test_a_names_only_dictionary_follows_the_common_nouns
      rows = [row(1, "lsj", "Μῆνις", gloss: "Menis"), row(2, "wiktionary-grc", "μῆνις", gloss: "wrath")]
      assert_equal %w[wiktionary-grc lsj], ranking.rank(rows, term: "μῆνις").map(&:dictionary_slug)
    end
  end
end
