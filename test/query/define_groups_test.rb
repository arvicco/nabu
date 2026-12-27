# frozen_string_literal: true

require "test_helper"
require "yaml"

module Query
  # Nabu::Query::DefineGroups — the grouped overview of a define lookup:
  # your word, then each similar word by name; inside each, the
  # languages (closest spelling first, one family's languages together);
  # inside a language, the senses merged only where the entries' own
  # glosses agree. Run on the real "Arhat" set (test/fixtures/
  # define-arhat: the open and attribution shelves; the non-commercial
  # half under local/fixtures/define-arhat).
  class DefineGroupsTest < Minitest::Test
    include StoreTestDB

    PUBLIC = File.join(Nabu::TestSupport.fixtures("define-arhat"), "entries.yml")
    RESTRICTED = "define-arhat"

    # The Sanskrit form table's answer for the form arhat, as the live
    # table gives it (the lemmas the annotated texts read it as).
    FormTable = Struct.new(:lemmas) do
      def lookup(term) = lemmas.fetch(term.to_s.downcase, []).map { |lemma| Struct.new(:lemma).new(lemma) }
    end
    FORMS = FormTable.new({ "arhat" => %w[arhant arh arha] })

    # The label facts the fixture recorded per dictionary, answered the
    # way Query::RecordLabels answers them.
    class FixtureLabels
      def initialize(sets)
        @lects = {}
        @names = {}
        sets.each do |set|
          languages = set.fetch("dictionaries").to_h { |d| [d.fetch("dictionary"), d.fetch("language")] }
          set.fetch("labels").each do |slug, facts|
            @lects[slug] = facts["lect"] if facts["lect"]
            @names[[languages.fetch(slug), facts["lect"]]] = facts.except("lect").transform_keys(&:to_sym)
          end
        end
      end

      def shelf_lects(slugs) = @lects.slice(*slugs)

      def names(language, lect: nil) = @names.fetch([language, lect], {})
    end

    def sets(restricted: false)
      out = [YAML.safe_load_file(PUBLIC)]
      if restricted
        restricted_guard!
        out << YAML.safe_load_file(File.join(Nabu::TestSupport.local_fixtures(RESTRICTED), "entries.yml"))
      end
      out
    end

    def restricted_guard!
      return if Nabu::TestSupport.local_fixtures?(RESTRICTED)

      skip "restricted fixture absent: local/fixtures/#{RESTRICTED} (the non-commercial shelves of the set)"
    end

    def load_catalog(loaded)
      db = store_test_db
      sources = {}
      dictionaries = {}
      loaded.each do |set|
        set.fetch("sources").each do |s|
          sources[s.fetch("source")] ||= db[:sources].insert(
            slug: s.fetch("source"), name: s.fetch("source_name"), adapter_class: "Fixture",
            license: s["license"], license_class: s.fetch("license_class")
          )
        end
        set.fetch("dictionaries").each do |d|
          dictionaries[d.fetch("dictionary")] ||= db[:dictionaries].insert(
            source_id: sources.fetch(d.fetch("source")), slug: d.fetch("dictionary"),
            title: d.fetch("title"), language: d.fetch("language")
          )
        end
        set.fetch("entries").each do |e|
          db[:dictionary_entries].insert(
            dictionary_id: dictionaries.fetch(e.fetch("dictionary")), urn: e.fetch("urn"),
            entry_id: e.fetch("entry_id"), key_raw: e.fetch("key_raw"), headword: e.fetch("headword"),
            headword_folded: e.fetch("headword_folded"), gloss: e["gloss"], body: e.fetch("body"),
            content_sha256: "x"
          )
        end
      end
      db
    end

    def overview(term = "Arhat", restricted: false)
      loaded = sets(restricted: restricted)
      catalog = load_catalog(loaded)
      lookup = Nabu::Query::Define.new(catalog: catalog, lects: nil, lila: nil, verb_lemma: nil,
                                       form_tables: nil, form_lemma: FORMS)
                                  .lookup(term, limit: nil)
      Nabu::Query::DefineGroups.new(labels: FixtureLabels.new(loaded)).build(lookup)
    end

    def word(groups, key) = groups.words.find { |w| w.key == key } || flunk("no word group #{key}")

    def names_of(word) = word.languages.map { |l| l.lect_name || l.language_name }

    # -- the lookup says how each row was reached -------------------------------

    def test_each_matched_row_carries_the_rule_that_reached_it
      catalog = load_catalog(sets)
      lookup = Nabu::Query::Define.new(catalog: catalog, lects: nil, lila: nil, verb_lemma: nil,
                                       form_tables: nil, form_lemma: FORMS).lookup("Arhat", limit: 2)
      assert_equal 2, lookup.entries.size, "the entries stay capped as before"
      assert_equal 13, lookup.matches.size, "the matches are every main entry, before any cap"
      rules = lookup.matches.to_h { |row| [row.fetch(:urn), row.fetch(:match_rule)] }
      assert_equal :exact, rules.fetch("urn:nabu:dict:wiktionary-sa:अर्हत्:noun")
      assert_equal :form_table, rules.fetch("urn:nabu:dict:dcs-lexicon:215650")
      refute rules.key?("urn:nabu:dict:oracc-dcclt-sux:o0024436"),
             "the Sanskrit form table reaches Sanskrit shelves only: Sumerian arha is not a form of arhat"
      assert_equal "Arhat", lookup.term
    end

    # -- your word first, whole ---------------------------------------------------

    def test_your_word_leads_and_holds_its_language_whole
      groups = overview
      first = groups.words.first
      assert_equal "exact", first.match
      assert_nil first.rule
      assert_equal ["Sanskrit"], names_of(first)
      assert_equal %w[dcs-lexicon dcs-senses ptg-san wiktionary-sa], first.languages.first.dictionaries.sort
    end

    def test_similar_words_are_named_each_with_the_rule_that_reached_it
      groups = overview
      similar = groups.words.drop(1)
      assert_equal %w[arha arhant arh], similar.map(&:key)
      similar.each do |w|
        assert_equal "similar", w.match
        assert_match(/Arhat/, w.rule, "the rule names the word typed")
        assert_match(/Sanskrit/, w.rule)
      end
      assert_equal %w[arha arhant arh], similar.map(&:headword)
    end

    # -- a table of one language answers for that language only -------------------

    def test_the_sanskrit_tables_bring_sanskrit_words_only
      groups = overview
      %w[arha arhant arh].each do |key|
        assert_equal ["Sanskrit"], names_of(word(groups, key)).uniq, key
        refute word(groups, key).languages.any?(&:look_alike), key
      end
    end

    # The same letters in other languages answer when typed themselves,
    # by closeness of spelling: arha in Slovene and Sumerian as typed,
    # Akkadian arhā only with its mark set aside.
    def test_the_same_letters_typed_answer_in_every_language
      arha = word(overview("arha"), "arha")
      assert_equal "exact", arha.match
      assert_equal ["Sanskrit", "Slovene", "Sumerian", "Neo-Babylonian Akkadian"], names_of(arha)
    end

    def test_one_familys_languages_stand_together
      names = names_of(word(overview("arh"), "arh"))
      koreanic = names.index("Koreanic")
      proto = names.index("Proto-Koreanic")
      assert_equal 1, (koreanic - proto).abs, "Koreanic and Proto-Koreanic adjacent: #{names.inspect}"
    end

    # -- merged by meaning, from the glosses alone ---------------------------------

    def test_glossaries_giving_the_same_gloss_make_one_row
      arha = word(overview("arha"), "arha")
      akkadian = arha.languages.find { |l| l.lect_name == "Neo-Babylonian Akkadian" }
      assert_equal 1, akkadian.senses.size
      sense = akkadian.senses.first
      assert_equal "every month", sense.gloss
      assert_equal 3, sense.dictionaries.size
      assert_equal "3 oracc dictionaries", sense.cited_by
      sumerian = arha.languages.find { |l| l.language_name == "Sumerian" }
      assert_equal([["half brick", 3]], sumerian.senses.map { |s| [s.gloss, s.dictionaries.size] })
    end

    def test_a_gloss_contained_in_another_joins_it
      sanskrit = overview.words.first.languages.first
      deserving = sanskrit.senses.find do |s|
        s.dictionaries.include?("wiktionary-sa") && s.gloss.start_with?("deserving")
      end
      assert deserving, sanskrit.senses.map(&:gloss).inspect
      assert_includes deserving.dictionaries, "dcs-lexicon",
                      "dcs-lexicon's longer gloss holds wiktionary-sa's (parentheses aside)"
      assert_match(/venerable/, deserving.gloss, "the row shows the containing gloss: merging loses no words")
    end

    def test_the_sense_bank_leads_its_language
      senses = overview.words.first.languages.first.senses
      assert_equal ["a Buddhist who has attained nirvana", "a Jaina Arhat"].sort,
                   senses.first(2).map(&:gloss).sort
      assert(senses.first(2).all?(&:sense_record))
      refute senses[2].sense_record
    end

    def test_distinct_glosses_stay_distinct
      senses = overview.words.first.languages.first.senses
      glosses = senses.map(&:gloss)
      assert_includes glosses, "應供"
      assert_equal glosses.uniq, glosses
    end

    # -- every row names its word; no row is blank -----------------------------------

    def test_every_row_names_the_matched_headword_in_its_own_script
      groups = overview
      groups.words.each do |w|
        w.languages.each do |l|
          l.senses.each { |s| refute_empty s.headwords, "#{w.key}/#{l.language}: #{s.gloss}" }
        end
      end
      sanskrit = groups.words.first.languages.first
      devanagari = sanskrit.senses.flat_map(&:headwords).find { |h| h.headword == "अर्हत्" }
      assert_equal "arhat", devanagari.romanized
      tibetan = word(overview("arh"), "arh").languages.find { |l| l.language_name == "Tibetan" }
      assert_equal([%w[ཨཱརཿ arh]], tibetan.senses.flat_map(&:headwords).map { |h| [h.headword, h.romanized] })
      latin = sanskrit.senses.flat_map(&:headwords).find { |h| h.headword == "arhat" }
      assert_nil latin.romanized, "a Latin-script headword needs no transliteration"
    end

    def test_an_entry_without_a_short_gloss_shows_the_first_words_of_its_body
      groups = overview
      groups.words.each do |w|
        w.languages.each do |l|
          l.senses.each { |s| refute s.gloss.to_s.strip.empty?, "blank row in #{w.key}/#{l.language}" }
        end
      end
      slovene = word(overview("arha"), "arha").languages.find { |l| l.language_name == "Slovene" }
      sense = slovene.senses.first
      assert sense.from_body
      assert_equal "sam. ž ♦ P: 2 (TO 1564, TC 1575)", sense.gloss, "the body, its headword dropped"
      tibetan = word(overview("arh"), "arh").languages.find { |l| l.language_name == "Tibetan" }
      assert tibetan.senses.first.from_body
      assert_operator tibetan.senses.first.gloss.length, :<=, Nabu::Query::DefineGroups::EXCERPT_CHARS + 1
    end

    # -- the count, in plain words ---------------------------------------------------

    def test_the_counts_and_the_summary_in_plain_words
      groups = overview
      assert_equal 13, groups.entries
      assert_equal 4, groups.words.size
      assert_equal 4, groups.dictionaries
      assert_equal 1, groups.languages
      assert_equal "13 entries in 4 dictionaries: your word Arhat in Sanskrit (6 entries); " \
                   "3 similar words — arha, arhant, arh — in 1 language (7 entries).", groups.summary
    end

    # A limit bounds the overview as it bounds the entries: the first rows
    # in rank order, the rest counted.
    def test_a_limit_keeps_the_first_rows_in_rank_order_and_counts_the_rest
      loaded = sets
      catalog = load_catalog(loaded)
      lookup = Nabu::Query::Define.new(catalog: catalog, lects: nil, lila: nil, verb_lemma: nil,
                                       form_tables: nil, form_lemma: FORMS).lookup("Arhat", limit: nil)
      groups = Nabu::Query::DefineGroups.new(labels: FixtureLabels.new(loaded)).build(lookup, limit: 1)
      first = lookup.matches.first
      assert_equal 1, groups.entries
      assert_equal 12, groups.hidden
      urns = groups.words.flat_map(&:languages).flat_map(&:urns)
      assert_equal [first.fetch(:urn)], urns
      assert_equal 0, overview.hidden, "no limit, nothing held back"
    end

    def test_the_overview_is_deterministic
      assert_equal overview, overview
    end

    def test_a_miss_is_an_empty_overview
      groups = overview("nowordlikethis")
      assert_empty groups.words
      assert_equal 0, groups.entries
    end

    # -- the non-commercial half: the whole Sanskrit picture -------------------------

    def test_the_whole_set_keeps_sanskrit_and_its_stages_together
      groups = overview(restricted: true)
      first = groups.words.first
      assert_equal ["Sanskrit"], names_of(first)
      sanskrit = first.languages.first
      %w[mw ap90 vcp dcs-senses wiktionary-sa].each { |slug| assert_includes sanskrit.dictionaries, slug }
      vcp = sanskrit.senses.find { |s| s.dictionaries == ["vcp"] }
      assert vcp.from_body, "the Vacaspatyam has no short gloss: its body opens the row"
      arhant = names_of(word(groups, "arhant"))
      assert_equal ["Sanskrit", "Sanskrit — Buddhist Hybrid Sanskrit"], arhant,
                   "the Old Uyghur arhant is the same letters, not a form the Sanskrit table reads"
      arh = names_of(word(groups, "arh"))
      assert_equal ["Sanskrit", "Vedic Sanskrit"], arh
      assert_equal 38, groups.entries, "the 12 rows of other languages' shelves are gone"
      assert_equal 12, groups.dictionaries
    end
  end
end
