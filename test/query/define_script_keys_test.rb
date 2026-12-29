# frozen_string_literal: true

require "test_helper"

module Query
  # `define` across scripts: a word typed in one script reaching a headword
  # the dictionary writes in another, each lookup naming the key that
  # matched while the headword stays the dictionary's own.
  #
  # - Latin letters → a headword in another script, by the romanization the
  #   entry itself carries (Wiktionary's forms tagged "romanization",
  #   projected as the romanization keys): matar → ματαρ, qore → 𐦳𐦣𐦫𐦡.
  # - Tamil script → the romanized TAMILEX lexicon (tam-Latn), by the
  #   query-side ISO 15919 transliteration: முறம் → muṟam.
  # - Hebrew script, final he ↔ final aleph, from a dictionary holding
  #   nothing under the typed spelling: the Arukh files
  #   the portico under אכסדרא, the reader types אכסדרה.
  #
  # The shelves load end-to-end from the real fixtures (adapter →
  # DictionaryLoader → EntryFacetBuilder with the shipped facet map); the
  # Arukh and the control entries are store rows carrying real headwords.
  class DefineScriptKeysTest < Minitest::Test
    include StoreTestDB

    SHELVES = {
      "wiktionary-xpg" => Nabu::Adapters::WiktionaryXpg,
      "wiktionary-xmr" => Nabu::Adapters::WiktionaryXmr,
      "wiktionary-xld" => Nabu::Adapters::WiktionaryXld,
      "tamilex-lexicon" => Nabu::Adapters::TamilexLexicon
    }.freeze

    def setup
      @catalog = class_template_db do |db|
        SHELVES.each do |slug, adapter_class|
          source = Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: adapter_class.name,
                                              license_class: "attribution")
          Nabu::Store::DictionaryLoader.new(db: db, source: source)
                                       .load_from(adapter_class.new, workdir: Nabu::TestSupport.fixtures(slug))
        end
        arukh = Nabu::Store::Source.create(slug: "arukh", name: "arukh", adapter_class: "Nabu::Adapters::Arukh",
                                           license_class: "attribution")
        store_entry(db, arukh, slug: "arukh", language: "heb", entry_id: "272:אכסדרא", headword: "אֶכְּסֶדְרַא")
        # A Latin-letter shelf holding the fold of muṟam: the Tamil
        # transliteration must never reach it.
        control = Nabu::Store::Source.create(slug: "control", name: "control", adapter_class: "T",
                                             license_class: "attribution")
        store_entry(db, control, slug: "control", language: "lat", entry_id: "muram", headword: "muram")
        facet_map = Nabu::FacetMap.load(File.join(Nabu::Config::PROJECT_ROOT, "config", "facet_map.yml"))
        Nabu::Store::EntryFacetBuilder.rebuild!(catalog: db, facet_map: facet_map)
      end
    end

    def self.store_entry(db, source, slug:, language:, entry_id:, headword:)
      dictionary = db[:dictionaries].where(slug: slug).get(:id) ||
                   db[:dictionaries].insert(source_id: source.id, slug: slug, title: slug, language: language)
      db[:dictionary_entries].insert(
        dictionary_id: dictionary, urn: "urn:nabu:dict:#{slug}:#{entry_id}", entry_id: entry_id,
        key_raw: entry_id, headword: headword,
        headword_folded: Nabu::Normalize.search_form(headword, language: language),
        body: headword, content_sha256: "x", revision: 1, withdrawn: false
      )
    end

    def store_entry(...) = self.class.store_entry(...)

    def define(lemma, **)
      Nabu::Query::Define.new(catalog: @catalog, lects: nil, lila: nil, form_lemma: nil, verb_lemma: nil,
                              form_tables: nil).run(lemma, **)
    end

    # -- Latin letters → the entry's own romanization ------------------------

    def test_latin_letters_reach_a_greek_letter_headword_by_its_romanization
      result = define("matar", lang: "xpg").first
      refute_nil result, "matar reaches the Phrygian ματαρ"
      assert_equal "ματαρ", result.headword
      assert_equal "mother", result.gloss
      assert_equal "matched by its romanization matar", result.matched
    end

    def test_latin_letters_reach_a_meroitic_headword_by_either_romanization
      result = define("qore", lang: "xmr").first
      assert_equal "𐦳𐦣𐦫𐦡", result.headword
      assert_equal "matched by its romanization qore", result.matched
      assert_equal "matched by its romanization qurə", define("qurə", lang: "xmr").first.matched
      assert_equal "𐦳𐦣𐦫𐦡", define("QORE").first.headword, "case folds; no --lang needed"
    end

    # Lydian 𐤡𐤦𐤭𐤠 'house': Wiktionary's pira and the letters' names
    # (LYDIAN LETTER B …) bira both reach it, each match said in words.
    def test_a_lydian_headword_is_reached_by_its_romanization_and_by_its_letter_names
      by_name = define("bira", lang: "xld").first
      refute_nil by_name, "bira reaches 𐤡𐤦𐤭𐤠"
      assert_equal "𐤡𐤦𐤭𐤠", by_name.headword
      assert_equal "matched by the letters' names: bira", by_name.matched
      assert_equal "matched by its romanization pira", define("pira", lang: "xld").first.matched
    end

    # A headword spelled as typed (Spanish matar 'to kill') ranks before
    # the entry only its romanization reached.
    def test_a_headword_spelled_as_typed_ranks_before_a_romanization_match
      store_entry(@catalog, Nabu::Store::Source.first!(slug: "control"), slug: "control-spa", language: "spa",
                                                                         entry_id: "matar", headword: "matar")
      results = define("matar", limit: nil)
      assert_equal %w[matar ματαρ], results.map(&:headword)
      assert_nil results.first.matched
    end

    def test_a_headword_typed_in_its_own_script_matches_directly
      result = define("ματαρ").first
      assert_equal "ματαρ", result.headword
      assert_nil result.matched
    end

    # -- Tamil script → the romanized lexicon (ISO 15919) --------------------

    def test_tamil_script_reaches_the_romanized_lexicon
      results = define("முறம்", dictionary: "tamilex-lexicon")
      refute_empty results, "முறம் reaches muṟam"
      assert_equal "muṟam", results.first.headword
      assert_equal "matched by the ISO 15919 transliteration of முறம்: muṟam", results.first.matched
      assert_equal "kāṉal", define("கானல்").first.headword
      dedr = results.first.facets.select { |facet| facet.facet == "dedr" }.map(&:value)
      assert_equal ["5005"], dedr, "the lemma id's DEDR number rides the card (muṟam[DEDR5005])"
    end

    # The lexicon's search key drops the diacritics, so āl 'banyan' and al
    # 'night' (both real headwords of the held lexicon) share one key: the
    # entry spelled as the transliteration reads ranks first.
    def test_the_transliterated_spelling_ranks_before_its_folded_neighbours
      source = Nabu::Store::Source.first!(slug: "tamilex-lexicon")
      store_entry(@catalog, source, slug: "tamilex-lexicon", language: "tam-Latn", entry_id: "al[DEDR235]",
                                    headword: "al")
      store_entry(@catalog, source, slug: "tamilex-lexicon", language: "tam-Latn", entry_id: "āl[DEDR382]",
                                    headword: "āl")
      assert_equal %w[āl al], define("ஆல்", dictionary: "tamilex-lexicon").map(&:headword)
    end

    def test_the_tamil_transliteration_reaches_only_the_romanized_tamil_shelf
      slugs = define("முறம்", limit: nil).map(&:dictionary_slug)
      refute_includes slugs, "control"
      assert_includes slugs, "tamilex-lexicon"
    end

    # -- the Ugaritic alphabet → the Ugaritic glossaries' transliteration ----

    # The ORACC dcclt glossary files bʿl 'lord' under its transliteration.
    def test_the_ugaritic_alphabet_reaches_the_transliterated_headword
      source = Nabu::Store::Source.create(slug: "oracc-dcclt-uga", name: "dcclt", adapter_class: "T",
                                          license_class: "open")
      store_entry(@catalog, source, slug: "oracc-dcclt-uga", language: "uga", entry_id: "x0025887", headword: "bʿl")
      store_entry(@catalog, source, slug: "control-akk", language: "akk", entry_id: "bel", headword: "bʿl")
      results = define("𐎁𐎓𐎍", limit: nil)
      assert_equal ["oracc-dcclt-uga"], results.map(&:dictionary_slug)
      assert_equal "matched by the Ugaritic alphabet transliteration of 𐎁𐎓𐎍: bʿl", results.first.matched
    end

    # -- the two surfaces: the assistant's record and the card ---------------

    def test_the_assistant_record_carries_the_match_and_a_headword_hit_does_not
      tools = Nabu::MCP::Tools.allocate
      assert_equal "matched by its romanization matar",
                   tools.send(:define_payload, define("matar", lang: "xpg").first)[:matched]
      refute tools.send(:define_payload, define("ματαρ").first).key?(:matched)
    end

    def test_the_card_prints_the_match_under_the_headword_line
      cli = Nabu::CLI.new
      out, = capture_io { cli.send(:print_define_entry, define("matar", lang: "xpg").first) }
      lines = out.lines.map(&:chomp)
      assert_match(/\Aματαρ \[xpg\] — /, lines[0])
      assert_includes lines, "  matched by its romanization matar"
    end

    # -- Hebrew script: final he ↔ final aleph on a miss ---------------------

    def test_final_he_reaches_a_headword_spelled_with_final_aleph
      result = define("אכסדרה", dictionary: "arukh").first
      refute_nil result, "אכסדרה reaches the Arukh's אכסדרא"
      assert_equal "אֶכְּסֶדְרַא", result.headword
      assert_equal "urn:nabu:dict:arukh:272:אכסדרא", result.urn
      assert_equal "matched by the spelling אכסדרא (final aleph for the final he of אכסדרה)", result.matched
    end

    # A direct hit in one dictionary (Jastrow's and Klein's אַכְסַדְרָה) does
    # not hide the Arukh, which files the word only as אכסדרא; inside a
    # dictionary that answered, the other spelling is never joined (מלכה
    # 'queen' is not מלכא 'the king').
    def test_the_alternation_joins_only_the_dictionaries_that_did_not_answer
      control = Nabu::Store::Source.first!(slug: "control")
      store_entry(@catalog, control, slug: "control-heb", language: "heb", entry_id: "אכסדרה", headword: "אכסדרה")
      store_entry(@catalog, control, slug: "control-heb", language: "heb", entry_id: "אכסדרא", headword: "אכסדרא")
      results = define("אכסדרה", limit: nil)
      assert_equal ["urn:nabu:dict:control-heb:אכסדרה", "urn:nabu:dict:arukh:272:אכסדרא"].sort,
                   results.map(&:urn).sort, "the Arukh joins; control's own אכסדרא does not"
      assert_nil results.find { |r| r.urn.include?("control-heb") }.matched
      assert_equal "matched by the spelling אכסדרא (final aleph for the final he of אכסדרה)",
                   results.find { |r| r.urn.include?("arukh") }.matched
    end

    # -- the grouped overview carries the note -----------------------------------

    def groups(lemma, **)
      lookup = Nabu::Query::Define.new(catalog: @catalog, lects: nil, lila: nil, form_lemma: nil, verb_lemma: nil,
                                       form_tables: nil).lookup(lemma, limit: nil, **)
      Nabu::Query::DefineGroups.new(labels: nil).build(lookup)
    end

    def test_a_romanization_match_is_your_word_and_its_row_says_how
      word = groups("matar", lang: "xpg").words.first
      assert_equal "exact", word.match
      head = word.languages.first.senses.first.headwords.first
      assert_equal "ματαρ", head.headword
      assert_equal "matched by its romanization matar", head.matched
    end

    def test_a_final_letter_spelling_rides_its_row_in_words
      head = groups("אכסדרה").words.first.languages.first.senses.first.headwords.first
      assert_equal "matched by the spelling אכסדרא (final aleph for the final he of אכסדרה)", head.matched
    end
  end
end
