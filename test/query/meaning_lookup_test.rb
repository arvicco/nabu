# frozen_string_literal: true

require "test_helper"

module Query
  # Nabu::Query::MeaningLookup: from an English meaning to the headwords of
  # one language whose definitions carry it. Every entry below is a real
  # held row, gloss and body head copied from the live shelf (2026-12-21):
  # ORACC RINAP 5 and Wiktionary Akkadian; Middle Liddell, Abbott-Smith,
  # LSJ and the Tyndale STEP Greek lexicon.
  class MeaningLookupTest < Minitest::Test
    include StoreTestDB

    ENTRIES = {
      %w[oracc-rinap-rinap5-akk akk] => [
        ["x000002600", "šarru", "king", "šarru — king (N)\n1. king\nforms: LUGAL, LUGAL.ME, MAN"],
        ["x000011370", "malku", "prince", "malku — prince (N)\n1. king\n2. ruler\nforms: ma-al-ki, mal-ku"],
        ["x000003080", "rubû", "ruler", "rubû — ruler (N)\n1. noble\n2. ruler\nforms: NUN, ru-be₂-e"],
        ["x000002590", "šarrūtu", "kingship", "šarrūtu — kingship (N)\n1. kingship\nforms: LUGAL-su, LUGAL-ti"]
      ],
      ["oracc-rinap-rinap5-akk-x-neoass", "akk-x-neoass"] => [
        ["x000002600", "šarru", "king", "šarru — king (N)\n1. king\nforms: LUGAL"]
      ],
      %w[wiktionary-akk akk] => [
        ["malkum:noun", "malkum", "king, prince, (foreign) ruler",
         "From Proto-Semitic *malk- (“king, prince”). Cognate with Arabic مَلِك (malik).\n" \
         "king, prince, (foreign) ruler"]
      ],
      %w[middle-liddell grc] => [
        ["n21156", "μῆνις", "wrath, anger",
         "μῆνις μῆνις, doric μᾶνις, ιος, ἡ, *μάω\n0. wrath, anger, of the gods, Hom."],
        ["n35874", "χόλος", "gall, bile",
         "χόλος χόλος, ὁ,\nI. like χόλη, gall, bile, Il.\nII. generally metaph. bile, gall, bitter anger, wrath, Hom."],
        ["n17982", "κίνδυνος", "a danger, risk, hazard, venture, enterprise",
         "κίνδυνος κίνδυ_νος, ὁ,\n0. a danger, risk, hazard, venture, enterprise, Lat. periculum"]
      ],
      %w[abbott-smith grc] => [
        ["ὀργή:G3709", "ὀργή", "impulse",
         "ὀργή, -ῆς, ἡ, [in LXX chiefly for אַף;]\n1 impulse, propensity, disposition.\n" \
         "2. anger, wrath;\n(a) of men: Mk 3:5"],
        ["βασιλεύς:G935", "βασιλεύς", "a king", "βασιλεύς, -έως, ὁ, [in LXX chiefly for מֶלֶךְ;]\na king: Mt 1:6 2:1"]
      ],
      %w[tbesg grc] => [
        ["G9744", "χόλος", "anger", "G9744\nχόλος (cholos) · G:N · anger\n1. like χόλη, gall, bile"],
        ["G8318", "μῆνις", "vehement anger", "G8318\nμῆνις (mēnis) · G:N-F · vehement anger"],
        ["G3710", "ὀργίζω", "to anger", "G3710\nὀργίζω (orgizō) · G:V · to anger"]
      ],
      %w[bailly grc] => [
        ["mhnis", "μῆνις", "colère durable, ressentiment", "ιος (ἡ) colère durable, ressentiment"]
      ]
    }.freeze

    def setup
      @catalog = class_template_db do |db|
        source = Nabu::Store::Source.create(slug: "shelf", name: "Shelf", adapter_class: "X",
                                            license_class: "attribution")
        ENTRIES.each do |(slug, language), entries|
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
    end

    def lookup(word, lang:) = Nabu::Query::MeaningLookup.new(catalog: @catalog).run(word, lang: lang)

    def headwords(result) = result.headwords.map(&:headword)

    def find(result, headword) = result.headwords.find { |hw| hw.headword == headword }

    def test_akkadian_king_answers_sarru_and_malku_defined_as_king
      result = lookup("king", lang: "akk")

      assert_equal %w[šarru malku malkum], headwords(result).first(3)
      assert_equal :defined, find(result, "šarru").tier
      assert_equal :defined, find(result, "malku").tier, "ORACC's first sense line \"1. king\" defines it"
      assert_equal "prince", find(result, "malku").gloss, "the entry's own guide word stays visible"
    end

    def test_whole_word_only_kingship_is_not_king
      refute_includes headwords(lookup("king", lang: "akk")), "šarrūtu"
      refute_includes headwords(lookup("anger", lang: "grc")), "κίνδυνος", "anger never matches danger"
    end

    def test_stage_tagged_glossaries_join_their_language_and_one_word_groups_across_dictionaries
      result = lookup("king", lang: "akk")

      assert_equal %w[oracc-rinap-rinap5-akk oracc-rinap-rinap5-akk-x-neoass], find(result, "šarru").dictionaries
      assert_includes result.searched.map(&:first), "oracc-rinap-rinap5-akk-x-neoass"
    end

    def test_defined_outranks_a_listed_sense_which_outranks_a_mention
      result = lookup("anger", lang: "grc")

      assert_equal :defined, find(result, "χόλος").tier, "tbesg's gloss is ‘anger’"
      assert_equal :sense, find(result, "μῆνις").tier, "‘wrath, anger’ lists it"
      assert_equal :sense, find(result, "ὀργή").tier, "Abbott-Smith's \"2. anger, wrath\""
      assert_equal :sense, find(result, "ὀργίζω").tier, "‘to anger’ is the verb sense, not defined as the noun"
      tiers = result.headwords.map { |hw| Nabu::Query::MeaningLookup::TIERS.index(hw.tier) }
      assert_equal tiers.sort, tiers, "groups order by tier"
      assert_equal "χόλος", headwords(result).first
    end

    def test_a_word_inside_a_sense_is_a_mention
      result = lookup("wrath", lang: "grc")

      assert_equal :sense, find(result, "χόλος").tier, "Middle Liddell's \"II. … bitter anger, wrath\""
      assert_equal :mention, lookup("bitter", lang: "grc").headwords.find { |hw| hw.headword == "χόλος" }.tier
    end

    def test_the_infinitive_query_finds_the_verb_defined
      assert_equal :defined, find(lookup("to anger", lang: "grc"), "ὀργίζω").tier
    end

    def test_coverage_names_every_dictionary_searched_and_how_many_matched
      result = lookup("anger", lang: "grc")

      searched = result.searched.to_h { |slug, _language, matched| [slug, matched] }
      assert_equal %w[abbott-smith bailly middle-liddell tbesg], searched.keys.sort
      assert_equal 0, searched.fetch("bailly"), "a French-defining dictionary is searched and honestly misses"
      assert_equal 3, result.matched_dictionaries
    end

    def test_folding_is_case_and_diacritic_insensitive_on_both_sides
      assert_equal "šarru", headwords(lookup("KING", lang: "akk")).first
      assert_includes headwords(lookup("colère", lang: "grc")), "μῆνις"
    end

    def test_an_unheld_language_searches_nothing_and_says_so
      result = lookup("king", lang: "lat")
      assert_empty result.headwords
      assert_empty result.searched
    end

    def test_greek_king_answers_basileus_from_its_a_king_gloss
      result = lookup("king", lang: "grc")
      assert_equal "βασιλεύς", headwords(result).first
      assert_equal :defined, result.headwords.first.tier, "the article a/an/the is dropped"
    end

    def test_withdrawn_entries_are_not_answers
      @catalog[:dictionary_entries].where(headword: "šarru").update(withdrawn: true)
      refute_includes headwords(lookup("king", lang: "akk")), "šarru"
    end

    def test_like_wildcards_in_the_word_are_literal
      assert_empty lookup("k_ng", lang: "akk").headwords
      assert_empty lookup("%", lang: "akk").headwords
    end

    def test_blank_word_or_missing_language_is_a_usage_error
      assert_raises(Nabu::Query::MeaningLookup::Error) { lookup("  ", lang: "akk") }
      assert_raises(Nabu::Query::MeaningLookup::Error) { lookup("king", lang: nil) }
    end
  end
end
