# frozen_string_literal: true

require "test_helper"

module Query
  # `show … --parallel LANG` over a STATED parallel: SuttaCentral's
  # parallels graph says SN 56.11 (Pāli) has a parallel in Toh 337 of the
  # Derge Kangyur (Classical Tibetan), at folio lines sa275a6–sa277a4. The
  # view follows that statement through the declared id mapping (d337 →
  # toh337) and shows the two side by side at the grain the statement
  # gives — never a sentence pairing nobody states — and says in words
  # what kind of counterpart it is and who states it.
  #
  # The texts are real lines of the two documents as the library holds
  # them; the edge details are SuttaCentral's own spellings as the
  # producer writes them.
  class StatedParallelTest < Minitest::Test
    include StoreTestDB

    SN = "urn:nabu:suttacentral:sn56.11"
    TOH337 = "urn:nabu:derge-kangyur:toh337"
    TOH31 = "urn:nabu:derge-kangyur:toh31"

    PALI = [
      ["0.3", "Dhammacakkappavattanasutta"],
      ["1.1", "Ekaṁ samayaṁ bhagavā bārāṇasiyaṁ viharati isipatane migadāye."],
      ["2.1", "“Dveme, bhikkhave, antā pabbajitena na sevitabbā."],
      ["2.2", "Katame dve?"]
    ].freeze

    TIBETAN = [
      ["275a.6", "༄༅། །རྒྱ་གར་སྐད་དུ། དྷརྨ་ཙཀྲ་སཱུ་ཏྲ། བོད་སྐད་དུ། ཆོས་ཀྱི་འཁོར་ལོའི་མདོ།"],
      ["275a.7", "གིས་ཐོས་པའི་དུས་གཅིག་ན། སངས་རྒྱས་བཅོམ་ལྡན་འདས་བཱ་རཱ་ཎ་སཱི་དྲང་སྲོང་སྨྲ་བའི་རི་དག"],
      ["275b.1", "སྡུག་བསྔལ་འཕགས་པའི་བདེན་པའོ་ཞེས་ཚུལ་བཞིན་ཡིད་ལ་བྱེད་པ་ན་མིག་སྐྱེས་སོ།"],
      ["277a.4", "འཁོར་ལོའི་མདོ་རྫོགས་སོ།།"]
    ].freeze

    def setup
      @catalog = store_test_db
      @journal = Nabu::Store::LinksJournal.migrate!(Nabu::Store::LinksJournal.connect("sqlite::memory:"))
      @sc = Nabu::Store::Source.create(slug: "suttacentral", adapter_class: "TestAdapter",
                                       name: "SuttaCentral — bilara-data segmented canon",
                                       license_class: "open")
      @derge = Nabu::Store::Source.create(slug: "derge-kangyur", name: "Digital Derge Kangyur",
                                          adapter_class: "TestAdapter", license_class: "open")
      @run_id = Nabu::Store::LinksJournal.record_run!(@journal, producer: "suttacentral", scope: "suttacentral",
                                                                params: { kind: "reference" }, code_version: "t")
    end

    def teardown
      @journal.disconnect
    end

    def document(source, urn, language, title, passages)
      row = Nabu::Store::Document.create(source_id: source.id, urn: urn, title: title, language: language,
                                         content_sha256: "x", revision: 1)
      passages.each_with_index do |(suffix, text), index|
        Nabu::Store::Passage.create(document_id: row.id, urn: "#{urn}:#{suffix}", sequence: index,
                                    language: language, text: text, text_normalized: text,
                                    content_sha_raw: "x", revision: 1)
      end
      row
    end

    def edge(from, to, detail)
      Nabu::Store::LinksJournal.write_edge!(@journal, from_urn: "urn:nabu:suttacentral:#{from}",
                                                      to_urn: "urn:nabu:suttacentral:#{to}", kind: "reference",
                                                      score: nil, run_id: @run_id, detail: detail)
    end

    def seed_sermon
      document(@sc, SN, "pli", "Saṁyutta Nikāya 56.11 — Dhammacakkappavattanasutta", PALI)
      document(@derge, TOH337, "xct", "The Sūtra of the Wheel of Dharma (chos kyi ’khor lo’i mdo)", TIBETAN)
      edge("sn56.11", "d337", "parallels sn56.11 ↔ ~d337#sa275a6-#sa277a4")
    end

    def names
      @names ||= Nabu::Query::RecordLabels.new(
        catalog: @catalog, lects: Nabu::Lects.load(Nabu::TestSupport.fixtures("nabu-lects"))
      )
    end

    def pair_up(urn, lang:)
      Nabu::Query::Parallel.new(catalog: @catalog, journal: @journal, names: names).run(urn, lang: lang)
    end

    def counterparts(urn)
      Nabu::Query::Parallel.new(catalog: @catalog, journal: @journal, names: names).counterparts(urn)
    end

    # -- the scenario: the first sermon, Pāli beside Tibetan ---------------------

    def test_the_pali_sentence_is_shown_beside_the_tibetan_range_suttacentral_states
      seed_sermon

      result = pair_up("#{SN}:2.1", lang: "xct")
      assert_equal TOH337, result.right&.urn, "followed through d337 → toh337"
      assert_equal :parallel, result.role
      assert_equal :stated, result.alignment
      assert_equal "SuttaCentral", result.stated_by
      assert_equal 1, result.groups.size
      block = result.groups.first
      assert_equal :block, block.kind
      assert_equal ["“Dveme, bhikkhave, antā pabbajitena na sevitabbā."], block.originals.map(&:text)
      assert_equal TIBETAN.map(&:last).join(" "), block.translation.text, "the whole stated range, once"
      assert_match(/folio lines 275a\.6–277a\.4/, block.label)
      refute block.approximate
    end

    def test_the_note_says_what_kind_of_counterpart_it_is_and_who_states_it
      seed_sermon

      note = pair_up("#{SN}:2.1", lang: "xct").alignment_note
      assert_match(/parallel, not a translation/, note)
      assert_match(/SuttaCentral/, note)
      assert_match(/Wheel of Dharma/, note)
      assert_match(/resembling/, note, "upstream's ~ mark is said in its own word")
      assert_match(/no sentence/, note)
      refute_match(/--[a-z]|urn:|\bd337\b/, note)
    end

    def test_the_modern_tibetan_code_reaches_the_classical_tibetan_parallel
      seed_sermon

      assert_equal TOH337, pair_up("#{SN}:2.1", lang: "bo").right&.urn
    end

    def test_a_whole_document_query_shows_every_line_beside_the_range
      seed_sermon

      result = pair_up(SN, lang: "xct")
      assert_equal 1, result.groups.size
      shown = result.groups.first.originals.map { |l| l.suffix.delete_prefix(":") }
      assert_equal PALI.map(&:first), shown
    end

    # -- which parallel, and how the rest are named --------------------------------

    def test_a_named_translation_still_wins_and_the_parallel_is_named_among_the_rest
      seed_sermon
      document(@sc, "#{SN}-en", "eng", "Linked Discourses 56.11",
               [["2.1", "“Mendicants, these two extremes should not be cultivated by one gone forth."]])

      result = pair_up("#{SN}:2.1", lang: nil)
      assert_equal "#{SN}-en", result.right.urn, "the translation is what the view shows unasked"
      assert_includes result.other_languages, "xct"
      parallel = counterparts("#{SN}:2.1").find { |c| c.language == "xct" }
      assert_equal :parallel, parallel&.role
    end

    def test_the_parallel_with_a_stated_place_is_preferred_and_the_other_is_named
      seed_sermon
      document(@derge, TOH31, "xct", "The Sūtra of Turning the Wheel of Dharma (chos 'khor rab tu bskor ba'i mdo)",
               [["180b.1", "ཀ"], ["180b.2", "ཁ"]])
      edge("sn56.11", "d31", "parallels sn56.11 ↔ d31")

      result = pair_up("#{SN}:2.1", lang: "xct")
      assert_equal TOH337, result.right.urn, "the finer stated grain first"
      assert_match(/Turning the Wheel of Dharma/, result.alignment_note, "the other Tibetan parallel is named")
    end

    def test_with_no_stated_place_the_whole_other_text_is_shown_and_said_so
      document(@sc, SN, "pli", "SN 56.11", PALI)
      document(@derge, TOH31, "xct", "The Sūtra of Turning the Wheel of Dharma", [["180b.1", "ཀ"], ["180b.2", "ཁ"]])
      edge("sn56.11", "d31", "parallels sn56.11 ↔ d31")

      block = pair_up("#{SN}:2.1", lang: "xct").groups.first
      assert_equal "ཀ ཁ", block.translation.text
      assert_match(/whole of the other text/, block.label)
      refute_match(/resembling/, pair_up("#{SN}:2.1", lang: "xct").alignment_note)
    end

    def test_a_stated_place_narrower_than_the_document_shows_only_that_place
      seed_sermon
      @journal[:links].update(detail: "parallels sn56.11 ↔ d337#sa275a7-#sa275b1")

      block = pair_up("#{SN}:2.1", lang: "xct").groups.first
      assert_equal TIBETAN[1..2].map(&:last).join(" "), block.translation.text
      assert_match(/folio lines 275a\.7–275b\.1/, block.label)
    end

    def test_a_mention_is_not_a_parallel
      seed_sermon
      @journal[:links].update(detail: "mentions sn56.11 ↔ ~d337#sa275a6-#sa277a4")

      assert_nil pair_up("#{SN}:2.1", lang: "xct").right
      assert_empty counterparts("#{SN}:2.1")
    end

    def test_a_sutra_standing_somewhere_within_a_whole_collection_is_not_offered
      document(@sc, SN, "pli", "SN 56.11", PALI)
      document(@sc, "urn:nabu:cbeta:T02n0125", "lzh", "增壹阿含經", [%w[1 聞如是]])
      edge("ea19.2", "sn56.11", "parallels ea19.2 ↔ ~sn56.11")

      assert_nil pair_up("#{SN}:2.1", lang: "lzh").right, "no place in the whole Āgama is stated"
    end

    # -- the other direction ---------------------------------------------------------

    def test_from_the_tibetan_the_pali_parallel_is_reached_through_the_mapping
      seed_sermon

      result = pair_up("#{TOH337}:275b.1", lang: "pli")
      assert_equal SN, result.right&.urn
      assert_equal :parallel, result.role
      block = result.groups.first
      assert_equal [TIBETAN[2].last], block.originals.map(&:text)
      assert_equal PALI.map(&:last).join(" "), block.translation.text
      assert_match(/whole of the other text/, block.label)
    end
  end
end
