# frozen_string_literal: true

require "test_helper"
require "json"

module Query
  # Nabu::Query::ReflexViews tier split (P26-0). The crosswalk read side keeps
  # +attested_count+ GOLD-ONLY — the number that has always meant "verified
  # annotation says this lemma is here" — and resolves a separate, labeled
  # +silver_count+ from the automatic-lemmatization rows beside it. A
  # silver-only reflex therefore reads (attested_count: nil, silver_count: n):
  # never a bare number a reader could take for gold. Shelf data is the real
  # wiktionary-recon fixture (the etym rig); the lemma index is the real
  # Indexer with a per-source tier map.
  class ReflexViewsTest < Minitest::Test
    include StoreTestDB

    BOG_URN = "urn:nabu:dict:wiktionary-sla-pro:bogъ:noun:2"

    # The shelf load is identical for every test: replayed once per class
    # into a template, each test gets its own fresh copy (StoreTestDB).
    def setup
      @catalog = class_template_db do |db|
        recon = Nabu::Store::Source.create(
          slug: "wiktionary-recon", name: "Wiktionary reconstructions (kaikki.org)",
          adapter_class: "Nabu::Adapters::WiktionaryRecon",
          license: "CC-BY-SA + GFDL", license_class: "attribution"
        )
        Nabu::Store::DictionaryLoader.new(db: db, source: recon)
                                     .load_from(Nabu::Adapters::WiktionaryRecon.new,
                                                workdir: Nabu::TestSupport.fixtures("wiktionary-recon"))
        Nabu::Store::Source.create(
          slug: "treebank", name: "Treebank", adapter_class: "TestAdapter", license_class: "open"
        )
        Nabu::Store::Source.create(
          slug: "auto", name: "Auto", adapter_class: "TestAdapter", license_class: "open"
        )
      end
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      @gold = Nabu::Store::Source.first!(slug: "treebank")
      @silver = Nabu::Store::Source.first!(slug: "auto")
    end

    def teardown
      @fulltext.disconnect
    end

    def make_passages(source:, language:, lemma:, form:, count:)
      urn_stem = "urn:nabu:test:#{source.slug}:#{language}"
      document = Nabu::Store::Document.create(
        source_id: source.id, urn: urn_stem, title: "T", language: language,
        content_sha256: "x", revision: 1, withdrawn: false
      )
      count.times do |i|
        Nabu::Store::Passage.create(
          document_id: document.id, urn: "#{urn_stem}:#{i + 1}", sequence: i,
          language: language, text: form, text_normalized: form,
          annotations_json: JSON.generate({ "tokens" => [{ "lemma" => lemma, "form" => form }] }),
          content_sha_raw: "x", revision: 1
        )
      end
    end

    def rebuild!(lemma_tiers: { "auto" => "silver" })
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext,
                                    lemma_tiers: lemma_tiers)
    end

    def bog_entry_id
      @catalog[:dictionary_entries].where(urn: BOG_URN).get(:id) || flunk("fixture entry missing")
    end

    def chu_bog_view
      views = Nabu::Query::ReflexViews.new(catalog: @catalog, fulltext: @fulltext)
                                      .for_entry(bog_entry_id)
      views.find { |v| v.language == "chu" && v.word == "богъ" } || flunk("chu богъ view missing")
    end

    # Migration 046: an entry's own etymon (an UP edge) is no cognate of it.
    def test_etymon_rows_stay_out_of_the_entrys_cognate_list
      @catalog[:dictionary_reflexes].insert(
        dictionary_entry_id: bog_entry_id, seq: 999, lang_code: "ine-pro", language: "ine-pro",
        word: "*bʰeh₂g-", word_folded: "bʰeh₂g-", borrowed: false, uncertain: false, relation: "inherited"
      )
      views = Nabu::Query::ReflexViews.new(catalog: @catalog, fulltext: @fulltext).for_entry(bog_entry_id)
      refute(views.any? { |v| v.language == "ine-pro" })
      assert(views.any? { |v| v.language == "chu" && v.word == "богъ" })
    end

    def test_attested_count_stays_gold_only_with_silver_count_beside_it
      make_passages(source: @gold, language: "chu", lemma: "богъ", form: "ба", count: 2)
      make_passages(source: @silver, language: "chu", lemma: "богъ", form: "богъ", count: 3)
      rebuild!

      view = chu_bog_view
      assert_equal 2, view.attested_count, "attested_count keeps its gold-only meaning"
      assert_equal 3, view.silver_count, "the automatic rows count BESIDE it, labeled"
    end

    def test_silver_only_reflex_reads_nil_attested_and_a_labeled_silver_count
      make_passages(source: @silver, language: "chu", lemma: "богъ", form: "богъ", count: 3)
      rebuild!

      view = chu_bog_view
      assert_nil view.attested_count, "silver alone never claims gold attestation"
      assert_equal 3, view.silver_count
    end

    def test_unattested_reflex_reads_nil_on_both_tiers
      rebuild!

      view = chu_bog_view
      assert_nil view.attested_count
      assert_nil view.silver_count, "absence stays honest on the silver side too"
      assert_nil view.equivalence_count, "and on the equivalence side (P34-3)"
    end

    # -- the equivalence tier (P34-3) ---------------------------------------
    # CEIPoM-style rows: Latin keys minted from scholar-curated
    # Classical-Latin equivalents on non-Latin passages. They surface as a
    # labeled +equivalence_count+ beside the gold count — never silently
    # dropped, never summed into attestation.

    def equivalence_source
      @equivalence_source ||= Nabu::Store::Source.create(
        slug: "cle", name: "CLE", adapter_class: "TestAdapter", license_class: "attribution"
      )
    end

    # The CEIPoM token shape: no "lemma" key, the CLE under latin_equivalent.
    def make_cle_passages(cle:, form:, count:, language: "osc")
      urn_stem = "urn:nabu:test:cle:#{language}"
      document = Nabu::Store::Document.create(
        source_id: equivalence_source.id, urn: urn_stem, title: "T", language: language,
        content_sha256: "x", revision: 1, withdrawn: false
      )
      count.times do |i|
        Nabu::Store::Passage.create(
          document_id: document.id, urn: "#{urn_stem}:#{i + 1}", sequence: i,
          language: language, text: form, text_normalized: form,
          annotations_json: JSON.generate(
            { "tokens" => [{ "lemma_id" => "1a", "latin_equivalent" => cle, "form" => form }] }
          ),
          content_sha_raw: "x", revision: 1
        )
      end
    end

    # A lat reflex row on the fixture entry — the crosswalk side the Latin
    # equivalence keys join against.
    def seed_lat_reflex(word)
      @catalog[:dictionary_reflexes].insert(
        dictionary_entry_id: bog_entry_id, seq: 99, lang_code: "lat", language: "lat",
        word: word, word_folded: Nabu::Normalize.search_form(word, language: "lat")
      )
    end

    def lat_view(word)
      views = Nabu::Query::ReflexViews.new(catalog: @catalog, fulltext: @fulltext)
                                      .for_entry(bog_entry_id)
      views.find { |v| v.language == "lat" && v.word == word } || flunk("lat #{word} view missing")
    end

    # Akkadian citation forms are written with and without mimation:
    # Wiktionary's Proto-Semitic *kalb- lists 𒌨 (kalbum), ORACC's gold
    # lemma is kalbu. The reflex counts under the form without the final
    # m, and says that is the spelling counted.
    def test_an_akkadian_reflex_with_mimation_counts_under_the_citation_form_without_it
      @catalog[:dictionary_reflexes].insert(
        dictionary_entry_id: bog_entry_id, seq: 98, lang_code: "akk", language: "akk",
        word: "𒌨", roman: "kalbum", word_folded: Nabu::Normalize.search_form("𒌨", language: "akk"),
        roman_folded: "kalbum"
      )
      make_passages(source: @gold, language: "akk", lemma: "kalbu", form: "kal-bu", count: 4)
      rebuild!

      views = Nabu::Query::ReflexViews.new(catalog: @catalog, fulltext: @fulltext).for_entry(bog_entry_id)
      kalbum = views.find { |v| v.language == "akk" } || flunk("akk view missing")
      assert_equal 4, kalbum.attested_count
      assert_equal "kalbu", kalbum.counted_form

      # And the walk from the attested word reaches the entry that lists it
      # with mimation: etym kalbu → the root listing 𒌨 (kalbum).
      reached = Nabu::Query::Etym.new(catalog: @catalog, fulltext: @fulltext, lects: nil).run("kalbu", lang: "akk")
      assert_includes reached.map(&:urn), BOG_URN
      everywhere = Nabu::Query::Etym.new(catalog: @catalog, fulltext: @fulltext, lects: nil).run("kalbu")
      assert_includes everywhere.map(&:urn), BOG_URN
      latin = Nabu::Query::Etym.new(catalog: @catalog, fulltext: @fulltext, lects: nil).run("kalbu", lang: "lat")
      refute_includes latin.map(&:urn), BOG_URN, "only Akkadian rows are asked the other spelling"
    end

    def test_equivalence_count_rides_labeled_beside_the_gold_count
      seed_lat_reflex("deus")
      make_passages(source: @gold, language: "lat", lemma: "deus", form: "dei", count: 2)
      make_cle_passages(cle: "deus", form: "deivai", count: 3)
      rebuild!(lemma_tiers: { "auto" => "silver", "cle" => "equivalence" })

      view = lat_view("deus")
      assert_equal 2, view.attested_count, "attested_count keeps its gold-only meaning"
      assert_equal 3, view.equivalence_count,
                   "the scholar-curated equivalence rows count BESIDE it, labeled"
      assert_nil view.silver_count
    end

    def test_equivalence_only_reflex_reads_nil_attested_and_a_labeled_count
      seed_lat_reflex("deus")
      make_cle_passages(cle: "deus", form: "deivai", count: 3)
      rebuild!(lemma_tiers: { "cle" => "equivalence" })

      view = lat_view("deus")
      assert_nil view.attested_count,
                 "equivalence alone never claims attestation — the text is not Latin"
      assert_equal 3, view.equivalence_count
    end

    # A fulltext index built before the tier column existed: every row is a
    # gold row (only gold sources existed then), so the whole count stays
    # attested_count — the borrowed_column? pre-migration precedent.
    def test_pre_tier_lemma_index_counts_as_gold
      make_passages(source: @gold, language: "chu", lemma: "богъ", form: "ба", count: 2)
      rebuild!(lemma_tiers: nil)
      @fulltext.alter_table(Nabu::Store::Indexer::LEMMA_TABLE) { drop_column :tier }
      @fulltext.drop_table?(Nabu::Store::LemmaFrequencies::TABLE) # a pre-tier index predates the census

      view = chu_bog_view
      assert_equal 2, view.attested_count
      assert_nil view.silver_count
    end

    # P42-1: etym/define resolve attestation counts from the lemma-frequency
    # census (a composite-index point lookup) instead of the per-language
    # passage_lemmas scan that made etym 9.0s. A fulltext predating the census
    # falls back to the live passage_lemmas path — identical counts.
    def test_counts_identical_with_and_without_the_frequency_census
      make_passages(source: @gold, language: "chu", lemma: "богъ", form: "ба", count: 2)
      make_passages(source: @silver, language: "chu", lemma: "богъ", form: "богъ", count: 3)
      rebuild!

      with_census = chu_bog_view
      assert_equal 2, with_census.attested_count
      assert_equal 3, with_census.silver_count

      @fulltext.drop_table(Nabu::Store::LemmaFrequencies::TABLE)
      refute Nabu::Store::LemmaFrequencies.available?(@fulltext)
      without_census = chu_bog_view
      assert_equal with_census.attested_count, without_census.attested_count
      assert_equal with_census.silver_count, without_census.silver_count
    end

    # The census is read for every reflex language at once: one statement
    # per entry, not one per language (bogъ's 54 languages each took one),
    # and a word counted in one language never lends its count to another.
    def test_the_census_is_read_once_for_every_reflex_language
      make_passages(source: @gold, language: "chu", lemma: "богъ", form: "ба", count: 2)
      make_passages(source: @gold, language: "ru", lemma: "богъ", form: "богъ", count: 4)
      rebuild!
      views = Nabu::Query::ReflexViews.new(catalog: @catalog, fulltext: @fulltext)
      reads = 0
      logger = Object.new
      logger.define_singleton_method(:info) do |sql|
        return unless sql.include?("`passage_count` FROM `lemma_frequencies`")

        reads += 1
      end
      %i[debug warn error].each { |level| logger.define_singleton_method(level) { |*| nil } }
      @fulltext.loggers << logger
      rows = views.for_entry(bog_entry_id)
      languages = rows.filter_map(&:language).uniq
      assert_operator languages.size, :>, 2, "the fixture entry states reflexes in several languages"
      assert_equal 1, reads
      assert_equal 2, rows.find { |v| v.language == "chu" && v.word == "богъ" }.attested_count
      refute(rows.any? { |v| v.language != "chu" && v.language != "ru" && v.attested_count })
    ensure
      @fulltext.loggers.delete(logger) if logger
    end
  end
end
