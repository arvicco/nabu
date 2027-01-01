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

    # Under a language the lemmas rank by their attestation in it: a lemma
    # some source verified (gold) before one only a lemmatizer proposed
    # (silver) — tulo, silver only, comes last though its spelling count
    # is high — and the spelling's passages in the language: tuli carries
    # tulit in five passages, four of them Finnish, so in Latin it counts
    # one; fio, the most attested Latin lemma here, carries the spelling
    # once and stays below fero. A lemma that is no word ("[!]", a
    # lemmatizer's mark for an unknown token) is never listed.
    def test_under_a_language_lemmas_rank_by_attestation_gold_before_silver
      with_corpus do |catalog, fulltext|
        result = form_of(catalog, fulltext).run("tulit", language: "lat")
        assert_equal([["fero", 2], ["fio", 1], ["tollo", 1], ["tuli", 1], ["tulo", 3]],
                     result.candidates.map { |c| [c.lemma, c.passages] })
      end
    end

    # The surface-form table is keyed by language, so under a language the
    # passages spelled are that language's: tuli carries tulit in five
    # passages, one of them Latin. A table built before the key counts
    # every language and the result says so (counted_in nil).
    def test_under_a_language_the_spelled_passages_are_that_languages
      with_corpus do |catalog, fulltext|
        result = form_of(catalog, fulltext).run("tulit", language: "lat")
        assert_equal "lat", result.counted_in
        assert_equal 1, result.candidates.find { |c| c.lemma == "tuli" }.passages
        assert_nil form_of(catalog, fulltext).run("tulit").counted_in, "no language named: every language"

        fulltext.drop_table(:lemma_forms)
        fulltext.create_table(:lemma_forms, without_rowid: true) do
          String :lemma_folded, null: false
          String :form_folded, null: false
          Integer :passage_count, null: false
          primary_key %i[lemma_folded form_folded]
        end
        Nabu::Store::LemmaForms.derive!(fulltext)
        Nabu::Query::LemmaFormIndex.ensure!(fulltext)
        old = form_of(catalog, fulltext).run("tulit", language: "lat")
        assert_nil old.counted_in, "a table without the key counts every language"
        assert_equal 5, old.candidates.find { |c| c.lemma == "tuli" }.passages
      end
    end

    # Without a language the lemmas are grouped by the language that
    # attests each most, the passages carrying the spelling deciding the
    # order inside a group and the order of the groups.
    # Noise is set aside, by rule, and the answer names what it set aside
    # and why: a lemma the lemmatizer proposed for this spelling alone
    # (automatic only, every attestation this spelling — ṯuluṯ for
    # tulit); a lemma of another language with under one in twenty of its
    # attestations here (tullo); a lemma that is itself a form of a lemma
    # listed above it (fert, a form of fero). The rules apply only when a
    # verified lemma heads the list, with a language named or not.
    def test_noise_is_set_aside_by_rule_and_named
      with_corpus do |catalog, fulltext|
        result = form_of(catalog, fulltext).run("tulit", language: "lat")
        lemmas = result.candidates.map(&:lemma)
        %w[ṯuluṯ tullo fert].each { |junk| refute_includes lemmas, junk }
        assert_includes lemmas, "tulo", "a silver lemma with spellings of its own stays"
        note = result.notes.find { |line| line.start_with?("set aside") }
        refute_nil note
        assert_match(/ṯuluṯ \(automatic, this spelling only\)/, note)
        assert_match(/tullo \(mostly another language/, note)
        assert_match(/fert \(itself a form of fero\)/, note)
        everywhere = form_of(catalog, fulltext).run("tulit").candidates.map(&:lemma)
        %w[ṯuluṯ fert].each { |junk| refute_includes everywhere, junk }
      end
    end

    # The Referenzkorpus Altdeutsch annotates some tokens with several
    # lemmas joined by ¦ ("edere¦esse" for a Latin est): that is no lemma
    # a reader can look up, so it is not offered as one; the answer names
    # it among what it set aside.
    def test_a_joined_lemma_is_not_offered_as_a_candidate
      with_corpus do |catalog, fulltext|
        result = form_of(catalog, fulltext).run("est", language: "lat")
        assert_equal %w[sum], result.candidates.map(&:lemma)
        note = result.notes.find { |line| line.start_with?("set aside") }
        refute_nil note
        assert_match(/edere¦esse \(several lemmas joined, 1 passage\)/, note)
        assert_equal %w[sum], form_of(catalog, fulltext).run("est").candidates.map(&:lemma)
      end
    end

    # Where the index keys each reading of a ReA joined lemma (LemmaKeys:
    # mih, lemma ih¦wir, in Notker's Psalter), the readings answer as
    # lemmas of their own and the joined form is not named as set aside.
    def test_a_joined_lemma_whose_readings_are_keyed_answers_by_its_readings
      with_corpus do |catalog, fulltext|
        result = form_of(catalog, fulltext).run("mih", language: "goh")
        assert_equal %w[ih wir], result.candidates.map(&:lemma)
        assert_nil(result.notes.find { |line| line.start_with?("set aside") })
      end
    end

    def test_without_a_language_the_lemmas_are_grouped_by_language
      with_corpus do |catalog, fulltext|
        groups = form_of(catalog, fulltext).run("tulit").by_language
        assert_equal %w[fin lat], groups.keys
        assert_equal %w[tulo fero fio tollo], groups.fetch("lat").map(&:lemma)
        assert_equal %w[tuli tulla tullo], groups.fetch("fin").map(&:lemma),
                     "with no language named, a lemma of Finnish is no stray"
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

    # ཆོས folds through the Tibetan index's EWTS transcode to "chos", the
    # letters an Old High German kiosan is spelled with: a lemma typed in
    # Tibetan script is a Tibetan word, so a lemma attested only outside
    # the Tibetan languages is no candidate for it. Typed in Latin letters
    # the spelling is no script claim and reaches both.
    def test_a_tibetan_script_form_keeps_to_the_tibetan_languages
      with_corpus do |catalog, fulltext|
        tibetan = form_of(catalog, fulltext).run("ཆོས")
        refute_includes tibetan.candidates.map(&:lemma), "kiosan"
        assert_equal %w[ཅོས], tibetan.others.map(&:lemma),
                     "the Tibetan ཅོས spelled ཆོས, named in its own script, not as the Latin cos"
        assert_equal(%w[xct], tibetan.candidates.flat_map(&:languages).uniq)
        latin = form_of(catalog, fulltext).run("chos").candidates.map(&:lemma)
        assert_includes latin, "kiosan"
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

    # The published Greek, Old Norse and Old Irish tables answer beside the
    # corpus (Query::PublishedFormLemma), each under its own language; an
    # unbuilt one under its language's scope is named.
    def test_the_published_greek_table_answers_with_its_word_class
      with_corpus do |catalog, fulltext|
        published = FakeShelf.new(resolver: FakeResolver.new([Nabu::Query::PublishedFormLemma::Row.new(
          lemma: "λέγω", pos: "verb", count: 801
        )]))
        result = Nabu::Query::FormOf.new(catalog: catalog, fulltext: fulltext, published: published)
                                    .run("ἔλεγε", language: "grc")
        assert_equal([["λέγω", "verb", 801]], result.published.map { |p| [p.lemma, p.pos, p.count] })
        assert_match(/grc/, result.published.first.table)
        latin = Nabu::Query::FormOf.new(catalog: catalog, fulltext: fulltext, published: published)
                                   .run("tulit", language: "lat")
        assert_empty latin.published, "a Latin scope reads none of the three"

        unbuilt = Nabu::Query::FormOf.new(catalog: catalog, fulltext: fulltext,
                                          published: FakeShelf.new(resolver: nil, state: :unbuilt))
                                     .run("ἔλεγε", language: "grc")
        assert_match(/published Ancient Greek form–lemma table is unbuilt/, unbuilt.notes.join)

        stale = Nabu::Query::FormOf.new(catalog: catalog, fulltext: fulltext,
                                        published: FakeShelf.new(resolver: nil, state: :stale,
                                                                 moved: ["normalize.rb"]))
                                   .run("ἔλεγε", language: "grc")
        assert_match(/published Ancient Greek form–lemma table is stale \(normalize\.rb moved since it was built\)/,
                     stale.notes.join, "a stale table names what moved")
      end
    end

    FakeResolver = Struct.new(:rows) do
      def lookup(_form) = rows
    end

    FakeShelf = Struct.new(:resolver_value, :state, :moved_files) do
      def initialize(resolver:, state: :fresh, moved: []) = super(resolver, state, moved)
      def resolver(_lane) = resolver_value
      def status(_lane) = state
      def moved(_lane) = moved_files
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
    # tulla spelled tulit; a Greek λέγω spelled ἔλεγε; a Tibetan ཆོས and
    # an Old High German kiosan spelled chos (the same folded letters); a
    # Tibetan ཅོས spelled ཆོས and a Latin cos (folded alike).
    def seed
      gold = Nabu::Store::Source.create(slug: "proiel", name: "PROIEL", adapter_class: "X", license_class: "open")
      silver = Nabu::Store::Source.create(slug: "silvery", name: "S", adapter_class: "X", license_class: "open")
      doc = document(gold, "urn:t:lat")
      passage(doc, 1, [%w[fero tulit]])
      passage(doc, 2, [%w[fero fert], %w[tollo tulit]])
      passage(doc, 3, [%w[fero fert]])
      passage(document(silver, "urn:s:lat"), 1, [%w[fero tulit]])
      (2..4).each { |n| passage(document(silver, "urn:s:lat#{n}"), 1, [%w[tulo tulit]]) }
      passage(document(silver, "urn:s:noise"), 1, [["[!]", "tulit"]])
      passage(document(silver, "urn:s:tulo"), 1, [%w[tulo tulo]])
      # Noise of three kinds (FormOf#drop_noise): a lemma a lemmatizer
      # proposed for this one spelling only (an echo); a lemma of another
      # language straying into Latin by one attestation; a form of fero
      # standing as its own lemma.
      passage(document(silver, "urn:s:echo"), 1, [%w[ṯuluṯ tulit]])
      (1..30).each do |n|
        passage(document(gold, "urn:t:stray#{n}", language: "fin"), 1, [%w[tullo tullo]], language: "fin")
      end
      passage(document(gold, "urn:t:stray"), 1, [%w[tullo tulit]])
      passage(document(gold, "urn:t:fert"), 1, [%w[fert tulit]])
      (1..4).each do |n|
        passage(document(gold, "urn:t:fin#{n}", language: "fin"), 1, [%w[tuli tulit]], language: "fin")
      end
      passage(document(gold, "urn:t:latuli"), 1, [%w[tuli tulit]])
      (1..6).each { |n| passage(document(gold, "urn:t:fio#{n}"), 1, [%w[fio fit]]) }
      passage(document(gold, "urn:t:fio7"), 1, [%w[fio tulit]])
      passage(document(gold, "urn:t:fin", language: "fin"), 1, [%w[tulla tulit]], language: "fin")
      passage(document(gold, "urn:t:grc", language: "grc"), 1, [%w[λέγω ἔλεγε]], language: "grc")
      passage(document(gold, "urn:t:cos", language: "lat"), 1, [%w[cos cos]])
      passage(document(silver, "urn:s:xct", language: "xct"), 1, [%w[ཆོས ཆོས]], language: "xct")
      passage(document(silver, "urn:s:xct2", language: "xct"), 1, [%w[ཅོས ཆོས]], language: "xct")
      passage(document(gold, "urn:t:goh", language: "goh"), 1, [%w[kiosan chos]], language: "goh")
      # ReA's joined lemma: one token annotated with two lemmas at once.
      (1..2).each { |n| passage(document(gold, "urn:t:sum#{n}"), 1, [%w[sum est]]) }
      passage(document(gold, "urn:t:rea"), 1, [%w[edere¦esse est]])
      # ReA's own source: its joined readings are keyed one by one.
      rea = Nabu::Store::Source.create(slug: "rea", name: "ReA", adapter_class: "X", license_class: "nc")
      passage(document(rea, "urn:t:rea-goh", language: "goh"), 1, [%w[ih¦wir mih]], language: "goh")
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
