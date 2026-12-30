# frozen_string_literal: true

require "test_helper"
require "tmpdir"

module Query
  # Nabu::Query::LemmaDocuments and the lemma search it serves under
  # document filters and in date order. The rig is the lemma-rollup one: a
  # catalog, the real Indexer writing passage_lemmas into an on-disk
  # fulltext file, and the real Store::LemmaRollup over both — so the
  # document-first read runs against the very rollup the `lemma` card
  # reads. The lemma/form pairs are the real UD Ancient Greek PROIEL ones
  # the lemma search tests use (λέγω: εἶπας, λέγειν, εἰπεῖν).
  #
  #   old      gold, composition 450–400 BCE (midpoint → 5th c. BCE)
  #   classic  gold, artifact 350–300 BCE, kind literary/poetry
  #   late     silver, artifact 101–200 CE
  #   undated  gold, no date
  class LemmaDocumentsTest < Minitest::Test
    include StoreTestDB

    def setup
      @dir = Dir.mktmpdir("nabu-lemma-documents")
      @fulltext_path = File.join(@dir, "fulltext.sqlite3")
      @catalog = store_test_db
      @gold = source("proiel")
      @silver = source("silvery")
    end

    def teardown
      @fulltext&.disconnect
      @catalog.disconnect
      FileUtils.rm_rf(@dir)
    end

    # -- rig -----------------------------------------------------------------

    def source(slug)
      Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: "TestAdapter", license_class: "open")
    end

    def document(source, urn)
      Nabu::Store::Document.create(source_id: source.id, urn: urn, title: urn, language: "grc",
                                   content_sha256: "x", revision: 1)
    end

    def passage(doc, sequence, text, lemmas)
      tokens = lemmas.map { |lemma, form| { "lemma" => lemma, "form" => form } }
      Nabu::Store::Passage.create(document_id: doc.id, urn: "#{doc.urn}:#{sequence}", sequence: sequence,
                                  language: "grc", text: text,
                                  text_normalized: Nabu::Normalize.search_form(text, language: "grc"),
                                  annotations_json: JSON.generate({ "tokens" => tokens }),
                                  content_sha_raw: "x", revision: 1)
    end

    def date(doc, not_before, not_after, date_class: "artifact")
      @catalog[:document_axes].insert(document_id: doc.id, not_before: not_before, not_after: not_after,
                                      date_class: date_class, axis_source: "test")
    end

    def seed(rollup: true)
      @undated = document(@gold, "urn:t:undated")
      passage(@undated, 1, "λέγειν", [%w[λέγω λέγειν]])
      @late = document(@silver, "urn:s:late")
      date(@late, 101, 200)
      passage(@late, 1, "εἰπεῖν", [%w[λέγω εἰπεῖν]])
      @classic = document(@gold, "urn:t:classic")
      date(@classic, -350, -300)
      @catalog[:document_facets].insert(document_id: @classic.id, facet: "kind", value: "literary/poetry")
      passage(@classic, 1, "λέγειν ἢ εἰπεῖν", [%w[λέγω λέγειν], %w[λέγω εἰπεῖν]])
      passage(@classic, 2, "Δελφῶν οἶδα", [%w[Δελφοί Δελφῶν], %w[οἶδα οἶδα]])
      @old = document(@gold, "urn:t:old")
      date(@old, -450, -400, date_class: "composition")
      passage(@old, 1, "σὺ δὲ εἶπας.", [%w[σύ σὺ], %w[λέγω εἶπας]])
      passage(@old, 2, "λέγειν", [%w[λέγω λέγειν]])
      index!
      Nabu::Store::LemmaRollup.rebuild!(catalog: @catalog, fulltext_path: @fulltext_path) if rollup
      @fulltext = Nabu::Store.connect_fulltext(@fulltext_path)
    end

    def index!
      fulltext = Nabu::Store.connect_fulltext(@fulltext_path)
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: fulltext, lemma_tiers: { "silvery" => "silver" })
    ensure
      fulltext&.disconnect
    end

    def searcher = Nabu::Query::LemmaSearch.new(catalog: @catalog, fulltext: @fulltext)

    def scope = Nabu::Query::LemmaDocuments.new(catalog: @catalog, fulltext: @fulltext)

    def variants = Nabu::Normalize.query_forms("λέγω")

    # -- the rollup's coverage gate ------------------------------------------

    def test_sources_are_the_rollups_when_it_covers_the_lemma
      seed
      assert_equal [@gold.id, @silver.id].sort, scope.sources(variants, languages: nil, gold_only: false).sort
      assert_equal [@gold.id], scope.sources(variants, languages: ["grc"], gold_only: true)
    end

    def test_sources_are_nil_without_a_rollup_that_counts_every_index_row
      seed(rollup: false)
      assert_nil scope.sources(variants, languages: nil, gold_only: false), "an unbuilt rollup covers nothing"

      Nabu::Store::LemmaRollup.rebuild!(catalog: @catalog, fulltext_path: @fulltext_path)
      @fulltext[:passage_lemmas].insert(lemma_folded: variants.first, lemma_raw: "λέγω", passage_id: 999_999,
                                        language: "grc", surface_forms: "λέγει", tier: "gold")
      assert_nil scope.sources(variants, languages: nil, gold_only: false),
                 "an index row the rollup does not count (a source synced since) refuses the shortcut"
    end

    # -- the document filters compose with the lemma ------------------------

    def test_a_date_window_keeps_the_attestations_of_documents_dated_in_it
      seed
      urns = searcher.run("λέγω", from: -500, to: -300).map(&:urn)
      assert_equal %w[urn:t:classic:1 urn:t:old:1 urn:t:old:2], urns,
                   "both classical documents, in the default order (tier, then passage); the late " \
                   "and undated ones fall out"
      assert_equal %w[urn:s:late:1], searcher.run("λέγω", from: 101, to: 200).map(&:urn)
    end

    # A licence alone reads document-first too, unless every source
    # holding the lemma is wholly of the class (then the window answers):
    # the walk judged every attestation through the catalog when few were
    # of the class.
    def test_a_licence_reads_document_first_unless_every_source_is_wholly_of_it
      seed
      @late.update(license_override: "nc")
      Nabu::Store::SourceStats.derive!(@catalog, note: "test")
      asked = 0
      original = Nabu::Query::LemmaDocuments.instance_method(:documents)
      Nabu::Query::LemmaDocuments.define_method(:documents) do |*args|
        asked += 1
        original.bind_call(self, *args)
      end
      assert_equal %w[urn:s:late:1], searcher.run("λέγω", license: "nc").map(&:urn)
      assert_equal 1, asked, "the silvery source is wholly nc: its documents were read"
      assert_empty searcher.run("λέγω", license: "restricted")
      assert_equal 1, searcher.count("λέγω", license: "nc")
      asked = 0
      @late.update(license_override: nil)
      Nabu::Store::SourceStats.derive!(@catalog, note: "test")
      assert_equal 5, searcher.run("λέγω", license: "open").size
      assert_equal 0, asked, "every source holding λέγω is wholly open: the window answers"
    ensure
      Nabu::Query::LemmaDocuments.define_method(:documents, original) if original
    end

    # Where the class holds most of the lemma's passages the window reads
    # first; a window that holds none of the class comes up short, and the
    # page is filled past it, document-first, never left short.
    def test_a_licence_window_that_comes_up_short_is_filled_past_it
      open_doc = document(@gold, "urn:t:open")
      11.times { |i| passage(open_doc, i + 1, "λέγειν", [%w[λέγω λέγειν]]) }
      closed = source("closed")
      closed.update(license_class: "nc")
      closed_doc = document(closed, "urn:c:nc")
      12.times { |i| passage(closed_doc, i + 1, "λέγειν", [%w[λέγω λέγειν]]) }
      index!
      Nabu::Store::LemmaRollup.rebuild!(catalog: @catalog, fulltext_path: @fulltext_path)
      Nabu::Store::SourceStats.derive!(@catalog, note: "test")
      @fulltext = Nabu::Store.connect_fulltext(@fulltext_path)
      search = searcher
      refute search.send(:license_document_first?, variants, { license: "nc" }, false),
             "the class holds most of the passages: the window reads first"
      assert_operator Nabu::Query::LemmaSearch::INNER_LIMIT_FACTOR, :<, 11, "the window ends inside the open run"
      assert_equal %w[urn:c:nc:1], search.run("λέγω", license: "nc", limit: 1).map(&:urn)
      assert_equal %w[urn:c:nc:1 urn:c:nc:2], search.run("λέγω", license: "nc", limit: 2).map(&:urn)
    end

    # Under filters answered at document grain the priced count judges no
    # rollup-tier attestation through the catalog: the documents passing
    # decide, so no ceiling binds it (the concordance total past its pool).
    def test_bounded_count_under_document_grain_filters_needs_no_judging
      seed
      @late.update(license_override: "nc")
      assert_equal 1, searcher.bounded_count("λέγω", ceiling: 0, license: "nc")
      assert_equal 4, searcher.bounded_count("λέγω", ceiling: 0, license: "open")
      assert_equal 3, searcher.bounded_count("λέγω", ceiling: 0, from: -500, to: -300)
      assert_equal 3, searcher.count("λέγω", from: -500, to: -300), "the same as the unpriced count"
    end

    def test_the_passage_walk_answers_the_same_without_a_rollup
      seed(rollup: false)
      assert_equal %w[urn:t:classic:1 urn:t:old:1 urn:t:old:2], searcher.run("λέγω", from: -500, to: -300).map(&:urn)
      assert_equal 3, searcher.count("λέγω", from: -500, to: -300)
    end

    def test_count_under_a_window_counts_every_attesting_passage_in_it
      seed
      assert_equal 3, searcher.count("λέγω", from: -500, to: -300)
      assert_equal 2, searcher.count("λέγω", from: -500, to: -401), "the 5th century: the old document only"
      assert_equal 5, searcher.count("λέγω"), "unfiltered: every attesting passage"
    end

    def test_kind_and_date_basis_compose_with_the_lemma
      seed
      assert_equal %w[urn:t:classic:1], searcher.run("λέγω", facets: { "kind" => "literary" }).map(&:urn)
      assert_equal %w[urn:t:old:1 urn:t:old:2], searcher.run("λέγω", date_basis: "composition").map(&:urn)
    end

    def test_morph_composes_with_a_date_window
      seed
      hits = searcher.run("λέγω", from: -500, to: -300, morph: "tense=pres")
      assert_empty hits, "these fixture tokens carry no morphology, so no token can satisfy the facet"
    end

    def test_a_withdrawn_passage_never_surfaces_under_a_document_filter
      seed
      @catalog[:passages].where(urn: "urn:t:old:2").update(withdrawn: true)
      assert_equal %w[urn:t:classic:1 urn:t:old:1], searcher.run("λέγω", from: -500, to: -300).map(&:urn)
      assert_equal 2, searcher.count("λέγω", from: -500, to: -300)
    end

    # The live catalog's language-index statistics (334 rows per value)
    # made a long passage-id probe walk the language index; the lemma lane
    # keeps the conjunct but never lets it drive the plan.
    def test_a_long_id_probe_reads_by_primary_key_whatever_the_language_statistics
      seed
      @catalog.run("ANALYZE")
      @catalog[:sqlite_stat1].where(tbl: %w[passages documents sources]).delete
      # The live catalog's own sqlite_stat1 rows for the three tables (2026-12-23).
      [["passages", "passages_language_index", "152627499 334"],
       ["passages", "passages_document_id_sequence_index", "152627499 1 1"],
       ["passages", "passages_urn_index", "152627499 1"], ["sources", "sources_slug_index", "572 1"],
       ["documents", "documents_language_index", "3707521 334"], ["documents", "documents_urn_index", "3707521 1"],
       ["documents", "documents_source_id_index", "3707521 501"]].each do |tbl, idx, stat|
        @catalog[:sqlite_stat1].insert(tbl: tbl, idx: idx, stat: stat)
      end
      @catalog.run("ANALYZE sqlite_schema")
      ids = (1..5_000).to_a
      plan = lambda do |dataset|
        sql = dataset.where(Sequel[:passages][:id] => ids).select(Sequel[:passages][:id]).sql
        @catalog.fetch("EXPLAIN QUERY PLAN #{sql}").map { |row| row[:detail] }
      end
      search = searcher
      plain = Nabu::Query::CatalogJoin.instance_method(:visible_passages).bind(search)
      assert(plan.call(plain.call(lang: "grc", license: nil)).any? { |step| step.include?("passages_language_index") },
             "control: under these statistics the plain conjunct drives the plan from the language index")
      probe = search.send(:visible_passages, lang: "grc", license: nil)
      refute(plan.call(probe).any? { |step| step.include?("passages_language_index") }, plan.call(probe).inspect)
      probe = probe.where(Sequel[:passages][:id] => ids)
      assert_equal 6, probe.count, "the language conjunct still holds (every seeded passage is grc)"
      latin = searcher.send(:visible_passages, lang: "lat", license: nil).where(Sequel[:passages][:id] => ids)
      assert_equal 0, latin.count
    end

    # -- the date order -------------------------------------------------------

    def test_sort_date_serves_the_oldest_first_each_with_its_date_and_basis
      seed
      search = searcher
      hits = search.run("λέγω", sort: :date)
      assert_equal %w[urn:t:old:1 urn:t:old:2 urn:t:classic:1 urn:s:late:1 urn:t:undated:1], hits.map(&:urn),
                   "5th c. BCE, 4th c. BCE, 2nd c. CE, then the undated document last"
      first = hits.first.date
      assert_equal [-5, "450–400 BCE", "composition"], [first.century, first.span, first.date_class]
      assert_equal "artifact", hits[2].date.date_class
      assert_equal "silver", hits[3].tier, "the automatic layer's hit keeps its tier label"
      refute hits.last.date.dated?
      assert_equal 1, search.undated_count, "the undated attestations are counted, never dropped"
    end

    def test_sort_date_honors_the_limit_and_the_filters
      seed
      assert_equal %w[urn:t:old:1], searcher.run("λέγω", sort: :date, limit: 1).map(&:urn)
      assert_equal %w[urn:t:classic:1 urn:s:late:1], searcher.run("λέγω", sort: :date, from: -350).map(&:urn)
      assert_equal %w[urn:t:old:1 urn:t:old:2 urn:t:classic:1 urn:t:undated:1],
                   searcher.run("λέγω", sort: :date, gold_only: true).map(&:urn)
    end

    def test_sort_date_without_a_rollup_takes_the_passage_walk
      seed(rollup: false)
      hits = searcher.run("λέγω", sort: :date)
      assert_equal %w[urn:t:old:1 urn:t:old:2 urn:t:classic:1 urn:s:late:1 urn:t:undated:1], hits.map(&:urn)
    end

    def test_an_unknown_sort_is_refused
      seed
      assert_raises(Nabu::Error) { searcher.run("λέγω", sort: :rank) }
    end

    # The date order's century is the lemma card's: the rollup's own
    # envelope-midpoint bucket for every document it dates.
    def test_the_date_order_reads_the_rollups_centuries
      seed
      ids = [@old, @classic, @late, @undated].map(&:id)
      rollup = Nabu::Store::LemmaRollup.document_dates(@catalog).all.to_h { |row| [row[:document_id], row[:century]] }
      dates = scope.in_date_order(ids)
      dates.select(&:dated?).each do |date|
        assert_equal rollup.fetch(date.document_id), date.century, "document #{date.document_id}"
      end
      assert_equal [@undated.id], dates.reject(&:dated?).map(&:document_id)
      refute rollup.key?(@undated.id), "the rollup leaves it undated too"
    end

    # The streamed date order (what the earliest passages read) gives the
    # same documents in the same order as the whole order, a slice at a
    # time, the undated ones last.
    def test_the_streamed_date_order_is_the_whole_order_a_slice_at_a_time
      seed
      ids = [@undated, @late, @classic, @old].map(&:id)
      whole = scope.in_date_order(ids)
      slices = scope.date_slices(ids, size: 2).to_a
      assert_equal [2, 2], slices.map(&:size)
      assert_equal whole, slices.flatten
      assert_equal [@old.id, @classic.id], slices.first.map(&:document_id)
    end

    # Documents whose date rows take every shape the rollup's envelope
    # rule distinguishes: an upstream row beside a silver estimate, a
    # silver estimate alone, a print edition's year beside a text date
    # and alone, a row with one bound, a row whose bounds are reversed,
    # an envelope whose earliest bound is centuries before its midpoint,
    # a row with no bound at all, the BCE/CE seam.
    def envelope_documents
      shapes = {
        "upstream-and-silver" => [[-200, -150, "artifact", "test"], [600, 700, "silver", "silver-dates"]],
        "silver-alone" => [[300, 400, "silver", "silver-dates"]],
        "edition-and-text" => [[1890, 1890, "edition", "test"], [50, 99, "composition", "test"]],
        "edition-alone" => [[1890, 1890, "edition", "test"]],
        "one-bound" => [[nil, -1, "artifact", "test"]],
        "after-only" => [[1, nil, "artifact", "test"]],
        "reversed" => [[900, 100, "artifact", "test"]],
        "wide" => [[-500, 1500, "artifact", "test"]],
        "unbounded-row" => [[nil, nil, "artifact", "test"]],
        "seam" => [[-1, 1, "artifact", "test"]]
      }
      shapes.map do |name, rows|
        doc = document(@gold, "urn:t:#{name}")
        rows.each do |not_before, not_after, klass, axis|
          @catalog[:document_axes].insert(document_id: doc.id, not_before: not_before, not_after: not_after,
                                          date_class: klass, axis_source: axis)
        end
        doc.id
      end
    end

    # The streamed order dates documents a century at a time from a cheap
    # lower bound (#century_floors) instead of dating them all first; the
    # order it gives is the one the rollup's centuries give, whatever the
    # date rows' shape, and so is its split between dated and undated.
    def test_the_floored_date_order_is_the_rollups_order_on_every_envelope
      seed
      ids = envelope_documents + [@undated, @late, @classic, @old].map(&:id)
      whole = scope.date_slices(ids, size: 3, centuries: scope.centuries(ids)).to_a.flatten
      assert_equal whole, scope.date_slices(ids, size: 3).to_a.flatten
      floors = scope.century_floors(ids)
      assert_equal scope.centuries(ids).keys.sort, floors.keys.sort, "dated by the floors as by the rollup"
      scope.centuries(ids).each { |id, century| assert_operator floors.fetch(id), :<=, century, "document #{id}" }
    end

    # The earliest slice is served without dating the documents that
    # cannot reach it: a document whose earliest bound is late is never
    # dated for a reader who wants the oldest few.
    def test_the_earliest_slice_dates_only_the_documents_that_can_precede_it
      seed
      late = Array.new(5) do |i|
        doc = document(@gold, "urn:t:medieval#{i}")
        date(doc, 1100, 1150)
        doc.id
      end
      asked = []
      rollup = Nabu::Store::LemmaRollup.singleton_class
      rollup.alias_method(:spied_document_dates, :document_dates)
      rollup.define_method(:document_dates) do |catalog, documents: nil|
        asked.concat(Array(documents))
        spied_document_dates(catalog, documents: documents)
      end
      first = scope.date_slices(late + [@old.id, @classic.id], size: 1).first
      assert_equal [@old.id], first.map(&:document_id)
      assert_empty asked & late, "the 12th-century documents were dated for the oldest one"
    ensure
      rollup.alias_method(:document_dates, :spied_document_dates)
      rollup.remove_method(:spied_document_dates)
    end

    # A document's passage ids need not be one run: a document loaded
    # beside another can interleave with it. The map from passage to
    # document holds either way.
    def test_passages_in_maps_interleaved_documents_exactly
      seed
      first = document(@gold, "urn:t:first")
      second = document(@gold, "urn:t:second")
      a1 = passage(first, 1, "λέγειν", [%w[λέγω λέγειν]])
      b1 = passage(second, 1, "λέγειν", [%w[λέγω λέγειν]])
      a2 = passage(first, 2, "εἰπεῖν", [%w[λέγω εἰπεῖν]])
      b2 = passage(second, 2, "οἶδα", [%w[οἶδα οἶδα]])
      wanted = [a1.id, b1.id, a2.id, @old.id].to_set
      found = scope.passages_in([first.id, second.id], wanted)
      assert_equal({ a1.id => first.id, b1.id => second.id, a2.id => first.id }, found)
      refute found.key?(b2.id)
    end

    # -- the early end ------------------------------------------------------

    # The whole read, for comparison: the early end refused.
    def whole_searcher
      search = searcher
      search.define_singleton_method(:early_end?) { |*| false }
      search
    end

    def answer(search, **)
      hits = search.run("λέγω", sort: :date, **)
      [hits.map { |hit| [hit.urn, hit.tier, hit.date] }, search.undated_count]
    end

    # An equivalence-tier attestation (a word glossed by λέγω, which the
    # rollup does not count) in an early document of its own source.
    def seed_equivalence
      gloss = source("ceipom")
      doc = document(gloss, "urn:c:gloss")
      date(doc, -620, -580)
      Nabu::Store::Passage.create(document_id: doc.id, urn: "urn:c:gloss:1", sequence: 1, language: "grc",
                                  text: "x", text_normalized: "x", content_sha_raw: "x", revision: 1,
                                  annotations_json: JSON.generate({ "tokens" => [{ "form" => "x",
                                                                                   "latin_equivalent" => "λέγω" }] }))
    end

    def reseed(**tiers)
      @fulltext&.disconnect
      fulltext = Nabu::Store.connect_fulltext(@fulltext_path)
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: fulltext,
                                    lemma_tiers: { "silvery" => "silver" }.merge(tiers))
      fulltext.disconnect
      Nabu::Store::LemmaRollup.rebuild!(catalog: @catalog, fulltext_path: @fulltext_path)
      @fulltext = Nabu::Store.connect_fulltext(@fulltext_path)
    end

    # Read from the early end, the page and the undated count are the
    # whole read's, under every limit, the gold-only view and a source.
    def test_the_early_end_answers_as_the_whole_read
      seed
      seed_equivalence
      reseed("ceipom" => "equivalence")
      [{}, { limit: 1 }, { limit: 2 }, { limit: 3 }, { gold_only: true }, { source: "proiel" }].each do |options|
        assert_equal answer(whole_searcher, **options), answer(searcher, **options), options.inspect
      end
      early = searcher
      early.define_singleton_method(:posting_tiers) { |*| raise "the whole read answered" }
      assert_equal answer(whole_searcher, limit: 3), answer(early, limit: 3), "read from the early end"
      assert_equal "urn:c:gloss:1", early.run("λέγω", sort: :date, limit: 1).first&.urn,
                   "the gloss of the 7th c. BCE comes first"
    end

    # The early end reads the sources holding the earliest attestations
    # and stops: a source whose attestations all stand later is never
    # read, its documents never dated, and the lemma's postings are never
    # read whole — the read does not grow with the lemma.
    def test_the_early_end_never_reads_the_late_sources
      seed
      late = source("late-bulk")
      20.times do |i|
        doc = document(late, "urn:l:#{i}")
        date(doc, 1500, 1520)
        passage(doc, 1, "λέγειν", [%w[λέγω λέγειν]])
      end
      reseed
      asked = []
      scope = Nabu::Query::LemmaDocuments
      scope.alias_method(:spied_documents, :documents)
      scope.define_method(:documents) do |source_ids, filters|
        asked.concat(source_ids)
        spied_documents(source_ids, filters)
      end
      search = searcher
      search.define_singleton_method(:posting_tiers) { |*| raise "the lemma's postings read whole" }
      hits = search.run("λέγω", sort: :date, limit: 2)
      assert_equal %w[urn:t:old:1 urn:t:old:2], hits.map(&:urn)
      refute_includes asked, late.id, "the late source's documents were read"
      assert_equal 1, search.undated_count
    ensure
      scope.alias_method(:documents, :spied_documents)
      scope.remove_method(:spied_documents)
    end

    # The undated count of the date order counts what search shows: a
    # retired edition's passage whose successor holds the same citation
    # is no hit, so it is not counted either, though its document passes.
    def test_the_undated_count_leaves_out_a_retired_copy
      seed
      perseus = Nabu::Store::Source.create(slug: "perseus-greek", name: "Perseus Greek",
                                           adapter_class: "Nabu::Adapters::Perseus", license_class: "open")
      work = "urn:cts:greekLit:tlg0012.tlg001"
      old = Nabu::Store::Document.create(source_id: perseus.id, urn: "#{work}.perseus-grc1", title: "t",
                                         language: "grc", content_sha256: "x", revision: 1, retired_upstream: true)
      live = Nabu::Store::Document.create(source_id: perseus.id, urn: "#{work}.perseus-grc2", title: "t",
                                          language: "grc", content_sha256: "x", revision: 1)
      [old, live].each do |doc|
        Nabu::Store::Passage.create(document_id: doc.id, urn: "#{doc.urn}:1.1", sequence: 1, language: "grc",
                                    text: "λέγειν", text_normalized: "λεγειν", content_sha_raw: "x", revision: 1,
                                    annotations_json: JSON.generate({ "tokens" => [{ "lemma" => "λέγω",
                                                                                     "form" => "λέγειν" }] }))
      end
      @fulltext.disconnect
      index!
      Nabu::Store::LemmaRollup.rebuild!(catalog: @catalog, fulltext_path: @fulltext_path)
      @fulltext = Nabu::Store.connect_fulltext(@fulltext_path)
      search = searcher
      hits = search.run("λέγω", sort: :date)
      refute_includes hits.map(&:urn), "#{work}.perseus-grc1:1.1"
      assert_includes hits.map(&:urn), "#{work}.perseus-grc2:1.1"
      assert_equal 2, search.undated_count, "the undated document and the live edition, not the retired copy"
    end
  end
end
