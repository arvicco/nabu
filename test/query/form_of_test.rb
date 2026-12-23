# frozen_string_literal: true

require "test_helper"
require "tmpdir"

module Query
  # Nabu::Query::FormOf: an inflected form → its lemma(s), read only from
  # precompiled tables — the lemma index's surface-form table through its
  # form index, the catalog lemma rollup for the per-language attestations
  # and sources, and (when fresh) the published Sanskrit form–lemma table.
  class FormOfTest < Minitest::Test
    def test_an_inflected_form_names_its_lemma_with_counts_and_sources
      with_corpus do |catalog, fulltext|
        result = form_of(catalog, fulltext).run("tulit", language: "lat")
        assert_equal :ok, result.status
        fero = result.candidates.first
        assert_equal "fero", fero.lemma
        assert_equal 2, fero.passages, "two passages carry tulit under fero"
        assert_equal({ "lat" => { "gold" => 3, "silver" => 1 } }, fero.attestations)
        assert_equal %w[proiel silvery], fero.sources
      end
    end

    def test_an_ambiguous_form_lists_every_lemma_with_counts
      with_corpus do |catalog, fulltext|
        result = form_of(catalog, fulltext).run("tulit", language: "lat")
        assert_equal([["fero", 2], ["tollo", 1]], result.candidates.map { |c| [c.lemma, c.passages] })
      end
    end

    def test_the_language_scope_drops_lemmas_never_attested_in_it
      with_corpus do |catalog, fulltext|
        scoped = form_of(catalog, fulltext).run("tulit", language: "lat").candidates.map(&:lemma)
        refute_includes scoped, "tulla", "the Finnish-tagged lemma carries the spelling but not in Latin"
        all = form_of(catalog, fulltext).run("tulit").candidates.map(&:lemma)
        assert_includes all, "tulla", "without a scope every lemma carrying the spelling is listed"
      end
    end

    def test_the_display_lemma_is_the_unfolded_one
      with_corpus do |catalog, fulltext|
        result = form_of(catalog, fulltext).run("ἔλεγε", language: "grc")
        assert_equal ["λέγω"], result.candidates.map(&:lemma)
        assert_equal "λεγω", result.candidates.first.key
      end
    end

    def test_a_form_nobody_carries_is_not_held
      with_corpus do |catalog, fulltext|
        result = form_of(catalog, fulltext).run("nusquamque", language: "lat")
        assert_equal :not_held, result.status
        assert_empty result.candidates
      end
    end

    def test_without_the_form_index_the_answer_is_a_hint_never_a_scan
      with_corpus do |catalog, fulltext|
        fulltext.drop_index(:lemma_forms, Nabu::Query::LemmaFormIndex::COLUMNS,
                            name: Nabu::Query::LemmaFormIndex::NAME)
        result = form_of(catalog, fulltext).run("tulit", language: "lat")
        assert_equal :unindexed, result.status
        assert_match(/rake index:lemma_form_index/, result.notes.join)
      end
    end

    def test_the_published_sanskrit_table_answers_with_its_part_of_speech
      with_corpus do |catalog, fulltext|
        shelf = FakeShelf.new(resolver: FakeResolver.new([Nabu::FormLemma::Candidate.new(
          lemma: "gam", lemma_id: "1", pos: "VERB", count: 4
        )]))
        result = Nabu::Query::FormOf.new(catalog: catalog, fulltext: fulltext, form_tables: shelf)
                                    .run("gacchati", language: "san")
        assert_equal :ok, result.status
        assert_equal([["gam", "VERB", 4]], result.published.map { |p| [p.lemma, p.pos, p.count] })
        latin = Nabu::Query::FormOf.new(catalog: catalog, fulltext: fulltext, form_tables: shelf)
                                   .run("gacchati", language: "lat")
        assert_empty latin.published, "a Latin scope never reads the Sanskrit table"
      end
    end

    def test_an_unbuilt_sanskrit_lane_under_a_sanskrit_scope_is_named
      with_corpus do |catalog, fulltext|
        shelf = FakeShelf.new(resolver: nil, state: :unbuilt)
        result = Nabu::Query::FormOf.new(catalog: catalog, fulltext: fulltext, form_tables: shelf)
                                    .run("gacchati", language: "san")
        assert_equal :not_held, result.status
        assert_match(/Sanskrit form–lemma table is unbuilt/, result.notes.join)
      end
    end

    FakeResolver = Struct.new(:rows) do
      def lookup(_form) = rows
    end

    FakeShelf = Struct.new(:resolver_value, :state) do
      def initialize(resolver:, state: :fresh) = super(resolver, state)
      def resolver(_lane) = resolver_value
      def status(_lane) = state
    end

    private

    def form_of(catalog, fulltext) = Nabu::Query::FormOf.new(catalog: catalog, fulltext: fulltext)

    def with_corpus
      Dir.mktmpdir("nabu-form-of") do |root|
        catalog_path = File.join(root, "catalog.sqlite3")
        fulltext_path = File.join(root, "fulltext.sqlite3")
        catalog = Nabu::Store.connect(catalog_path)
        Nabu::Store.migrate!(catalog)
        Nabu::Store.setup!(catalog)
        seed
        fulltext = Nabu::Store.connect_fulltext(fulltext_path)
        Nabu::Store::Indexer.rebuild!(catalog: catalog, fulltext: fulltext, lemma_tiers: { "silvery" => "silver" })
        Nabu::Query::LemmaFormIndex.ensure!(fulltext)
        Nabu::Store::LemmaRollup.rebuild!(catalog: catalog, fulltext_path: fulltext_path)
        yield catalog, fulltext
      ensure
        fulltext&.disconnect
        catalog&.disconnect
      end
    end

    # fero: two passages spelled tulit (one gold, one silver) + two gold
    # spelled fert; tollo: one passage spelled tulit; a Finnish-tagged
    # tulla spelled tulit; a Greek λέγω spelled ἔλεγε.
    def seed
      gold = Nabu::Store::Source.create(slug: "proiel", name: "PROIEL", adapter_class: "X", license_class: "open")
      silver = Nabu::Store::Source.create(slug: "silvery", name: "S", adapter_class: "X", license_class: "open")
      doc = document(gold, "urn:t:lat")
      passage(doc, 1, [%w[fero tulit]])
      passage(doc, 2, [%w[fero fert], %w[tollo tulit]])
      passage(doc, 3, [%w[fero fert]])
      passage(document(silver, "urn:s:lat"), 1, [%w[fero tulit]])
      passage(document(gold, "urn:t:fin", language: "fin"), 1, [%w[tulla tulit]], language: "fin")
      passage(document(gold, "urn:t:grc", language: "grc"), 1, [%w[λέγω ἔλεγε]], language: "grc")
    end

    def document(source, urn, language: "lat")
      Nabu::Store::Document.create(source_id: source.id, urn: urn, title: urn, language: language,
                                   content_sha256: "x", revision: 1)
    end

    def passage(doc, sequence, pairs, language: "lat")
      tokens = pairs.map { |lemma, form| { "lemma" => lemma, "form" => form } }
      text = pairs.map(&:last).join(" ")
      Nabu::Store::Passage.create(document_id: doc.id, urn: "#{doc.urn}:#{sequence}", sequence: sequence,
                                  language: language, text: text, text_normalized: text,
                                  annotations_json: JSON.generate({ "tokens" => tokens }),
                                  content_sha_raw: "x", revision: 1)
    end
  end
end
