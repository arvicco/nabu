# frozen_string_literal: true

require "test_helper"

module Query
  # Nabu::Query::WordStages: one word joined to its entries in the
  # dictionaries of its other stages (Old English → Middle English →
  # English), through the edges the shelf already holds — the typed etymon
  # rows (an entry's own "inherited from") read both ways, and the
  # descendant lists. The shelves load end-to-end from the real
  # wiktionary-ang and wiktionary-enm fixtures: Old English *word* lists
  # Middle English *word* among its descendants, and Middle English *word*
  # states it is inherited from Old English *word*.
  class WordStagesTest < Minitest::Test
    include StoreTestDB

    ANG_WORD = "urn:nabu:dict:wiktionary-ang:word:noun:1"
    ENM_WORD = "urn:nabu:dict:wiktionary-enm:word:noun:1"

    def setup
      @catalog = class_template_db do |db|
        { "ang" => Nabu::Adapters::WiktionaryAng, "enm" => Nabu::Adapters::WiktionaryEnm }.each do |code, adapter|
          source = Nabu::Store::Source.create(slug: "wiktionary-#{code}", name: "Wiktionary #{code}",
                                              adapter_class: adapter.name, license: "CC-BY-SA + GFDL",
                                              license_class: "attribution")
          Nabu::Store::DictionaryLoader.new(db: db, source: source)
                                       .load_from(adapter.new, workdir: Nabu::TestSupport.fixtures("wiktionary-#{code}"))
        end
      end
      @lects = Nabu::Lects.load(Nabu::TestSupport.fixtures("nabu-lects"))
    end

    def stages(urns, lects: @lects, **)
      Nabu::Query::WordStages.new(catalog: @catalog, lects: lects, **).for_urns(urns)
    end

    def test_old_english_word_reaches_its_middle_english_entry
      found = stages([ANG_WORD])
      enm = found.find { |stage| stage.language == "enm" } || flunk("no Middle English stage: #{found.inspect}")
      assert_equal :later, enm.direction
      assert_includes enm.entries.map(&:urn), ENM_WORD
      entry = enm.entries.find { |e| e.urn == ENM_WORD }
      assert_equal "word", entry.headword
      assert_equal "wiktionary-enm", entry.dictionary_slug
      assert_equal %w[ang word], [entry.from_language, entry.from_word]
    end

    def test_middle_english_word_reaches_its_old_english_entries_upward
      found = stages([ENM_WORD])
      ang = found.find { |stage| stage.language == "ang" } || flunk("no Old English stage: #{found.inspect}")
      assert_equal :earlier, ang.direction
      assert_includes ang.entries.map(&:urn), ANG_WORD
      assert_equal "inherited", ang.entries.find { |e| e.urn == ANG_WORD }.basis
    end

    # The descendant list's own spelling variants that the shelf holds no
    # entry for (enm vord, weord, …) join nothing; the start entry's own
    # urns never repeat as a stage entry.
    def test_only_held_entries_print_and_the_start_entries_never_repeat
      found = stages([ANG_WORD, ENM_WORD])
      urns = found.flat_map { |stage| stage.entries.map(&:urn) }
      refute_includes urns, ANG_WORD
      refute_includes urns, ENM_WORD
      assert(found.all? { |stage| stage.entries.any? })
    end

    # A descendant in a language off the word's own line of stages (a
    # borrowing flagged by the list, or a lect the registry does not
    # descend from the start) is not a stage.
    def test_a_borrowed_descendant_is_not_a_stage
      dict = @catalog[:dictionaries].insert(source_id: @catalog[:sources].get(:id), slug: "test-sco",
                                            title: "Test Scots", language: "sco")
      @catalog[:dictionary_entries].insert(dictionary_id: dict, entry_id: "wird", urn: "urn:nabu:dict:test-sco:wird",
                                           key_raw: "wird", headword: "wird", headword_folded: "wird",
                                           body: "wird", content_sha256: "x", withdrawn: false)
      assert(stages([ANG_WORD]).any? { |stage| stage.language == "sco" },
             "Scots descends from Middle English in the registry: a later stage")
      @catalog[:dictionary_reflexes].where(language: "sco").update(borrowed: true)
      refute(stages([ANG_WORD]).any? { |stage| stage.language == "sco" }, "a borrowing is not a stage")
    end

    # A stage entry's gloss laid cut inside its leading note
    # (Query::GlossMend) shows as define shows it: the first sense after
    # the note.
    def test_a_stage_gloss_cut_inside_its_note_is_mended
      @catalog[:dictionary_entries].where(urn: ENM_WORD).update(
        gloss: "(also wurd, werd; cf", body: "(also wurd, werd; cf. OE word) a word, speech\nmore"
      )
      enm = stages([ANG_WORD]).find { |stage| stage.language == "enm" }
      assert_equal "a word, speech", enm.entries.find { |e| e.urn == ENM_WORD }.gloss
    end

    def test_without_the_registry_the_stated_relations_still_join
      enm = stages([ANG_WORD], lects: nil).find { |stage| stage.language == "enm" }
      assert_includes enm.entries.map(&:urn), ENM_WORD
    end

    def test_entries_per_language_are_capped_and_the_rest_counted
      dict = @catalog[:dictionaries].insert(source_id: @catalog[:sources].get(:id), slug: "test-enm",
                                            title: "Test Middle English", language: "enm")
      3.times do |index|
        @catalog[:dictionary_entries].insert(dictionary_id: dict, entry_id: "word#{index}",
                                             urn: "urn:nabu:dict:test-enm:word#{index}", key_raw: "word",
                                             headword: "word", headword_folded: "word", body: "word",
                                             content_sha256: "x", withdrawn: false)
      end
      enm = stages([ANG_WORD], per_language: 2).find { |stage| stage.language == "enm" }
      assert_equal 2, enm.entries.size
      assert_equal 2, enm.more
    end

    def test_excluded_license_classes_are_not_served
      @catalog[:sources].where(slug: "wiktionary-enm").update(license_class: "restricted")
      refute(stages([ANG_WORD], exclude_license: %w[restricted]).any? { |stage| stage.language == "enm" })
    end

    # Old High German *kuning* as the shelf holds it: Wiktionary's entry
    # lists Middle High German künic/künec and German König among its
    # descendants (one flat list); the German headword sits on a shelf
    # filed under the ISO 639-3 spelling deu (a bilingual German→Erzya
    # dictionary), and no Middle High German entry for the word is held.
    def german_king
      source = @catalog[:sources].get(:id)
      goh = @catalog[:dictionaries].insert(source_id: source, slug: "test-goh", title: "Test OHG", language: "goh")
      deu = @catalog[:dictionaries].insert(source_id: source, slug: "test-deu", title: "Test German", language: "deu")
      kuning = insert_entry(goh, "kuning", "kuning")
      insert_entry(deu, "König", "konig")
      [%w[gmh künic kunic], %w[gsw Künig kunig], %w[de König konig], %w[gmh künec kunec]]
        .each_with_index do |(language, word, folded), seq|
          @catalog[:dictionary_reflexes].insert(dictionary_entry_id: kuning, seq: seq, lang_code: language,
                                                language: language, word: word, word_folded: folded)
        end
      @catalog[:dictionary_entries].where(id: kuning).get(:urn)
    end

    def insert_entry(dictionary, headword, folded)
      slug = @catalog[:dictionaries].where(id: dictionary).get(:slug)
      @catalog[:dictionary_entries].insert(dictionary_id: dictionary, entry_id: headword,
                                           urn: "urn:nabu:dict:#{slug}:#{headword}", key_raw: headword,
                                           headword: headword, headword_folded: folded, body: headword,
                                           content_sha256: "x", withdrawn: false)
    end

    # A descendant named under one code (de) joins a shelf filed under the
    # registry's alias of it (deu → de in the codemap): the same language.
    def test_a_stage_joins_a_shelf_filed_under_a_registry_alias_of_its_code
      german = stages([german_king]).find { |stage| stage.language == "de" } || flunk("no German stage")
      assert_equal :later, german.direction
      assert_equal ["urn:nabu:dict:test-deu:König"], german.entries.map(&:urn)
      assert_equal "deu", german.entries.first.language
    end

    # The rung between two held stages that the shelf names but holds no
    # entry for is still a stage of the line: Middle High German künic,
    # künec — stated, entryless — sits between kuning and König, so the
    # line reads OHG → MHG → NHG. A language off the line (Alemannic, a
    # sister of German under MHG) with no entry is not offered.
    def test_an_entryless_rung_between_held_stages_reads_in_line
      found = stages([german_king])
      assert_equal %w[gmh de], found.map(&:language)
      rung = found.first
      assert_empty rung.entries
      assert_equal %w[kunic kunec], rung.words
      assert_equal %w[künic künec], rung.spellings
      assert_equal :later, rung.direction
    end

    def test_without_the_registry_no_entryless_rung_is_offered
      refute(stages([german_king], lects: nil).any? { |stage| stage.entries.empty? })
    end

    # The plan is a fixed handful of indexed reads, whatever the lists'
    # length: the start keys, then per hop the reflex rows both ways and
    # one entry resolution.
    def test_the_walk_is_a_bounded_number_of_statements
      count = 0
      @catalog.loggers << (logger = Logger.new(nil))
      logger.define_singleton_method(:info) { |msg = nil| count += 1 if msg.to_s.include?("SELECT") }
      stages([ANG_WORD])
      assert_operator count, :>, 1, "the logger saw the walk"
      assert_operator count, :<=, 1 + (Nabu::Query::WordStages::MAX_HOPS * 3)
    ensure
      @catalog.loggers.delete(logger)
    end
  end
end
