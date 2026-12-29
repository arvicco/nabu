# frozen_string_literal: true

require "test_helper"

module MCP
  # nabu_define `meaning` (the CLI's `define --meaning`): from a word of the
  # defining language to the headwords defined with it. The shelf rows are
  # real held entries (gloss and body head copied from the live catalog,
  # 2026-12-21): ORACC RINAP 5 Akkadian, Abbott-Smith and the Tyndale STEP
  # Greek lexicon.
  class ToolsMeaningTest < Minitest::Test
    include StoreTestDB

    ENTRIES = {
      %w[oracc-rinap-rinap5-akk akk open] => [
        ["x000002600", "šarru", "king", "šarru — king (N)\n1. king\nforms: LUGAL, LUGAL.ME, MAN"],
        ["x000011370", "malku", "prince", "malku — prince (N)\n1. king\n2. ruler\nforms: ma-al-ki, mal-ku"]
      ],
      %w[abbott-smith grc open] => [
        ["βασιλεύς:G935", "βασιλεύς", "a king", "βασιλεύς, -έως, ὁ, [in LXX chiefly for מֶלֶךְ;]\na king: Mt 1:6 2:1"]
      ],
      %w[tbesg grc restricted] => [
        ["G9744", "χόλος", "anger", "G9744\nχόλος (cholos) · G:N · anger\n1. like χόλη, gall, bile"]
      ]
    }.freeze

    def setup
      @catalog = class_template_db do |db|
        ENTRIES.each do |(slug, language, license), entries|
          source = Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: "X", license_class: license)
          dict = db[:dictionaries].insert(source_id: source.id, slug: slug, title: slug, language: language)
          entries.each do |entry_id, headword, gloss, body|
            db[:dictionary_entries].insert(
              dictionary_id: dict, entry_id: entry_id, urn: "urn:nabu:dict:#{slug}:#{entry_id}", key_raw: headword,
              headword: headword, headword_folded: Nabu::Normalize.search_form(headword, language: language),
              gloss: gloss, body: body, content_sha256: "x", withdrawn: false
            )
          end
        end
      end
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      Nabu::Store::MeaningIndex.rebuild!(catalog: @catalog, fulltext: @fulltext)
    end

    def teardown
      @fulltext.disconnect
    end

    def call(args, fulltext: @fulltext)
      Nabu::MCP::Tools.new(catalog: @catalog, fulltext: fulltext).call("nabu_define", args)
    end

    def payload(args, **) = JSON.parse(call(args, **)[:content].fetch(0).fetch(:text))

    def test_meaning_answers_headwords_across_languages_with_their_tier_and_dictionaries
      answer = payload({ "meaning" => "king" })

      assert_nil answer.fetch("lang")
      heads = answer.fetch("headwords")
      assert_equal %w[malku šarru βασιλεύς], heads.map { |hw| hw.fetch("headword") }.sort
      sarru = heads.find { |hw| hw.fetch("headword") == "šarru" }
      assert_equal({ "headword" => "šarru", "language" => "akk", "tier" => "defined", "gloss" => "king",
                     "urn" => "urn:nabu:dict:oracc-rinap-rinap5-akk:x000002600",
                     "dictionaries" => ["oracc-rinap-rinap5-akk"], "written" => %w[LUGAL LUGAL.ME] }, sarru)
      assert_equal 3, answer.fetch("total")
      assert_equal 2, answer.fetch("searched"), "the restricted shelf is out of scope by default"
      assert_equal %w[abbott-smith oracc-rinap-rinap5-akk],
                   answer.fetch("matched").map { |row| row.fetch("dictionary") }.sort
    end

    def test_lang_narrows_and_limit_caps_with_an_honest_note
      answer = payload({ "meaning" => "king", "lang" => "akk", "limit" => 1 })

      assert_equal 1, answer.fetch("headwords").size
      assert_equal 2, answer.fetch("total")
      assert_match(/^1 of 2 headwords, defined first — raise limit/, answer.fetch("note"))
    end

    def test_restricted_dictionaries_join_only_on_request
      assert_empty payload({ "meaning" => "anger" }).fetch("headwords")
      answer = payload({ "meaning" => "anger", "include_restricted" => true })
      assert_equal(%w[χόλος], answer.fetch("headwords").map { |hw| hw.fetch("headword") })
    end

    def test_without_the_index_a_language_free_lookup_is_a_note_and_lang_still_answers
      blank = Nabu::Store.connect_fulltext("sqlite::memory:")
      refusal = call({ "meaning" => "king" }, fulltext: blank)
      assert_match(/needs the meaning index/, refusal[:content].fetch(0).fetch(:text))

      answer = payload({ "meaning" => "king", "lang" => "akk" }, fulltext: blank)
      assert_equal(%w[malku šarru], answer.fetch("headwords").map { |hw| hw.fetch("headword") })
    ensure
      blank&.disconnect
    end

    def test_meaning_is_one_of_lemma_root_or_meaning
      assert_raises(Nabu::MCP::Tools::InvalidArguments) { call({ "meaning" => "king", "lemma" => "šarru" }) }
      assert_raises(Nabu::MCP::Tools::InvalidArguments) { call({ "meaning" => "king", "root" => "rHm" }) }
    end
  end
end
