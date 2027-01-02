# frozen_string_literal: true

module Nabu
  module Ops
    # The standalone corpus-wide builder pass (P104): timeline →
    # place apply → facets → kind axis → … → lemma rollups, in rebuild's own order with
    # rebuild's own arguments — over a LIVE catalog. Exists because
    # rebuilds are owner-fired inter-phase steps (owner rule
    # 2026-09-26): a phase whose live changes are builder-side
    # (facet_map/kind_map rules, timeline lanes) refreshes projections
    # through this seam instead of firing a library-wide replay. Every
    # builder invoked is drop-and-reproject, so the pass is idempotent
    # and db/ stays a pure function of the permanent folders.
    module BuilderRefresh
      Summary = Data.define(:honkoku_ndl, :timeline, :facets, :kinds, :passage_facets, :entities, :loans,
                            :entry_facets, :lect_rows,
                            :dictionary_stats, :derge_titles,
                            :aes_titles,
                            :lemma_rollups, :works, :form_tables, :century_words, :century_terms,
                            :passage_strata, :sign_search, :tier_runs, :lemma_totals,
                            :findspot_texts, :source_words) do
        def initialize(source_words: nil, **) = super
      end

      # The builders in run order — each one's wall time is a stage_timings
      # row (kind KIND, scope SCOPE), with the whole pass as TOTAL.
      STAGES = [
        "honkoku ndl catalog",
        "timeline",
        "silver dates",
        "silver meter",
        "artifact scripts",
        "place apply",
        "facets",
        "kind axis",
        "passage facets",
        "entity index",
        "loan index",
        "entry facets",
        "lect facets",
        "dictionary stats",
        "derge titles",
        "aes titles",
        "works",
        "lemma totals",
        "lemma rollups",
        "century words",
        "century terms",
        "passage strata",
        "sign search",
        "tier runs",
        "findspot texts",
        "source words",
        "form tables"
      ].freeze
      KIND = "builders"
      SCOPE = "corpus"
      TOTAL = "total"

      # Every `rake builders:` task and the full-rebuild stages that do its
      # work (RebuildProfile::CORPUS_STAGE_LABELS keys, or the fulltext
      # index stage), so a full rebuild leaves none of them to run. A task
      # no rebuild stage covers would be listed in OUTSIDE_REBUILD with its
      # reason; the suite fails on a builders: task in neither.
      REBUILD_COVERAGE = {
        "refresh" => %w[honkoku_ndl_catalog timeline silver_dates silver_meter artifact_scripts place_apply
                        facets kind_axis passage_facets entity_index loan_index entry_facets lect_facets
                        dictionary_stats derge_titles aes_titles works fulltext_index lemma_rollups century_words
                        century_terms passage_strata sign_search tier_runs findspot_texts source_words form_tables],
        # the index derives the frequency table and its totals together
        # (Store::LemmaFrequencies.rebuild!); each lemma-shelf lane moves
        # them by its own delta
        "lemma_totals" => %w[fulltext_index],
        "century_words" => %w[century_words],
        "century_terms" => %w[century_terms],
        "source_words" => %w[source_words],
        "passage_strata" => %w[passage_strata],
        "sign_search" => %w[sign_search],
        "tier_runs" => %w[tier_runs],
        "findspot_texts" => %w[findspot_texts],
        # the tables a load leaves behind, each rebuilt whole by the run
        "behind" => %w[passage_strata century_terms tier_runs findspot_texts],
        "form_tables" => %w[form_tables],
        # Store::LemmaRollup.rebuild! re-derives the same-sentence links first
        "same_sentence" => %w[lemma_rollups],
        "works" => %w[works],
        "kinds" => %w[kind_axis],
        # Store::SourceStats.derive! fills the override passage counts
        "override_passages" => %w[stats],
        # the one-source slices: the whole-library stages re-derive every slice
        "facets" => %w[facets],
        "passage_dates" => %w[timeline],
        "metadata_dates" => %w[timeline],
        "entry_facets" => %w[entry_facets]
      }.freeze

      # `rake builders:` tasks no rebuild stage covers, each with its reason.
      OUTSIDE_REBUILD = {}.freeze

      # Opens each stage on the progress reporter and times it, recording
      # it as it ends (so a killed refresh keeps the stages it finished),
      # and the whole pass at #finish!. A nil +ledger+ only times (the
      # ledger convention: no ledger, no record).
      class StageClock
        def initialize(ledger:, clock:, progress:)
          @ledger = ledger
          @clock = clock
          @progress = progress
          @current = nil
        end

        def stage(label)
          @progress&.stage(label)
          now = @clock.call
          close(now)
          @first ||= now
          @current = label
          @started = now
        end

        def finish!
          now = @clock.call
          close(now)
          record(TOTAL, now - @first) if @first
        end

        private

        def close(now)
          record(@current, now - @started) if @current
          @current = nil
        end

        def record(stage, seconds)
          Store::StageTimings.record!(@ledger, kind: KIND, scope: SCOPE, stage: stage, seconds: seconds)
        end
      end

      MONOTONIC = -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }

      module_function

      # The stages of +summary+ that ended without writing what they were
      # asked to (a builder that could not build, a source left stale):
      # one report line each, empty when every stage wrote. The rake task
      # exits non-zero on any — a pass is never reported done over a table
      # it left unbuilt. (A builder whose build came out empty where rows
      # were held raises instead: Store::BuilderWrite::EmptyBuild.)
      def failures(summary)
        lines = []
        terms = summary.century_terms
        lines << Store::CenturyTermWords.report_line(terms) if terms&.problem
        words = summary.source_words
        lines << Store::SourceWords.report_line(words) if words&.problem
        strata = summary.passage_strata
        lines << Store::PassageStrata.report_line(strata) if strata && !strata.unwritten.empty?
        lines
      end

      # +ledger+: the history ledger the builders' wall times land in
      # (Store::StageTimings), nil = not recorded; +clock+ the seconds
      # source (monotonic; injectable for tests).
      def run(catalog:, config:, progress: nil, ledger: nil, clock: MONOTONIC)
        canonical_dir = config.canonical_dir
        timer = StageClock.new(ledger: ledger, clock: clock, progress: progress)
        # The honkoku <- NDL catalog join FIRST: the facet map and the
        # timeline below project the record it writes.
        timer.stage("honkoku ndl catalog")
        honkoku_ndl = HonkokuNdlCatalog.new(catalog: catalog, canonical_dir: canonical_dir).run
        timer.stage("timeline")
        timeline = Store::TimelineBuilder.rebuild!(catalog: catalog, canonical_dir: canonical_dir)
        # P122-1: the armed silver-date lane re-projects behind the timeline.
        timer.stage("silver dates")
        Store::SilverDates.replay!(catalog: catalog, shelf: DateShelf.present(config))
        # P152: the armed silver-meter lane re-projects (never over gold).
        timer.stage("silver meter")
        Store::SilverMeter.replay!(catalog: catalog, shelf: MeterShelf.present(config))
        # The timeline rebuild drops EVERY axis row, this lane included —
        # before 2026-10-13 only a full rebuild restored it (the refresh
        # served script-axis queries without the artifact-script rows).
        timer.stage("artifact scripts")
        Store::ArtifactScripts.derive!(catalog, config_path: config.artifact_scripts_path,
                                                registry: Lects.load_default(config: config))
        timer.stage("place apply")
        PlaceApply.run(catalog: catalog, canonical_dir: canonical_dir)
        timer.stage("facets")
        facets = Store::FacetBuilder.rebuild!(catalog: catalog,
                                              facet_map: FacetMap.load_default(config: config))
        timer.stage("kind axis")
        kinds = Store::KindBuilder.rebuild!(catalog: catalog,
                                            kinds: Kinds.load_default(config: config),
                                            progress: progress, canonical_dir: canonical_dir)
        # The passage-grain facet lane (facet_map.yml passage_fields).
        timer.stage("passage facets")
        passage_facets = Store::PassageFacetBuilder.rebuild!(catalog: catalog,
                                                             facet_map: FacetMap.load_default(config: config))
        # The inline-entity index (config/entity_index.yml's roster).
        timer.stage("entity index")
        entities = Store::EntityIndex.rebuild!(catalog: catalog,
                                               sources: Store::EntityIndex.load_default(config: config))
        # The loans posting (Store::LoanIndex's roster).
        timer.stage("loan index")
        loans = Store::LoanIndex.rebuild!(catalog: catalog)
        # The dictionary-entry facet lane (facet_map.yml entry_fields).
        timer.stage("entry facets")
        entry_facets = Store::EntryFacetBuilder.rebuild!(catalog: catalog,
                                                         facet_map: FacetMap.load_default(config: config))
        # P106-7: the lect facet joins the sanctioned in-phase
        # pass — the one rebuild-only derivation a killed rebuild could
        # strand dark corpus-wide (the 2026-09-26 incident); with it ride
        # the two cheap censuses derived in the same breath (P106-1/-5).
        timer.stage("lect facets")
        lect_rows = Store::LectFacets.rebuild!(catalog: catalog,
                                               registry: Lects.load_default(config: config),
                                               progress: progress)
        timer.stage("dictionary stats")
        dictionary_stats = Store::DictionaryStats.rebuild!(catalog: catalog,
                                                           lects: Lects.load_default(config: config),
                                                           shelf_dates: LectShelfDates.load_default(config: config))
        timer.stage("derge titles")
        derge_titles = E84000DergeTitles.new(catalog: catalog, canonical_dir: canonical_dir).run
        # The AES <- AED title join (same post-load mold, aed headers).
        timer.stage("aes titles")
        aes_titles = AesAedTitles.new(catalog: catalog, canonical_dir: canonical_dir).run
        timer.stage("works")
        works = Store::WorkRegistry.rebuild!(catalog: catalog)
        # The gold and silver totals per language (Store::LemmaFrequencies
        # totals), re-summed from the live index's frequency table.
        timer.stage("lemma totals")
        lemma_totals = lemma_totals!(config.fulltext_path)
        # P121-2: the lemma attestation rollups LAST — they read the
        # timeline just re-projected (and the live fulltext index), so the
        # `lemma` / `language --curve/--mixing` desks follow every refresh.
        # Its lemma rollup reads in pieces, one durable line each.
        timer.stage("lemma rollups")
        lemma_rollups = Store::LemmaRollup.rebuild!(catalog: catalog, fulltext_path: config.fulltext_path,
                                                    progress: progress && ->(line) { progress.note(line) })
        # The words of the dated library per century (Store::CenturyWords),
        # off the same live index and the timeline just re-projected.
        timer.stage("century words")
        century_words = Store::CenturyWords.rebuild!(catalog: catalog, fulltext_path: config.fulltext_path)
        # The most frequent terms' diachrony counted ahead
        # (Store::CenturyTermWords), stamped with the century words just
        # derived and each source's index state.
        timer.stage("century terms")
        century_terms = Store::CenturyTermWords.rebuild!(catalog: catalog, fulltext_path: config.fulltext_path)
        # The prepared sample strata (Store::PassageStrata): re-read for
        # the sources whose holdings, replay or dates moved — the timeline
        # just re-projected included (wholesale when nothing is built yet or
        # the builder's code moved).
        timer.stage("passage strata")
        passage_strata = Store::PassageStrata.refresh!(catalog: catalog)
        # The sign search index (Store::SignSearch): the shelves and sign
        # lists, each glyph weighed by the live character postings.
        timer.stage("sign search")
        sign_search = Store::SignSearch.rebuild!(catalog: catalog, canonical_dir: canonical_dir,
                                                 fulltext_path: config.fulltext_path)
        # Each source's runs of passage ids (Store::TierRuns): the
        # passages added since the last build filed onto the runs.
        timer.stage("tier runs")
        tier_runs = Store::TierRuns.refresh!(catalog: catalog)
        # The distinct findspot texts of the id-less documents
        # (Store::FindspotTexts): what the place card's unlinked tail reads.
        timer.stage("findspot texts")
        findspot_texts = Store::FindspotTexts.refresh!(catalog: catalog)
        # Each source's words per language and the copy runs the word
        # commands leave out (Store::SourceWords), off the tier runs just
        # filed and the live index.
        timer.stage("source words")
        source_words = Store::SourceWords.rebuild!(catalog: catalog, fulltext_path: config.fulltext_path)
        # The precompiled form tables behind define's Sanskrit and Latin
        # fallbacks (Query::FormTables): f(canonical) only, self-stamped —
        # rebuilt when a canonical file or the shaping code moved, kept
        # otherwise.
        timer.stage("form tables")
        form_tables = Query::FormTables.ensure!(path: config.form_tables_path, canonical_dir: canonical_dir)
                                       .merge(Query::PublishedFormLemma.ensure!(path: config.form_tables_path,
                                                                                canonical_dir: canonical_dir))
        timer.finish!
        Summary.new(honkoku_ndl: honkoku_ndl, timeline: timeline, facets: facets, kinds: kinds,
                    passage_facets: passage_facets, entities: entities, loans: loans, entry_facets: entry_facets,
                    lect_rows: lect_rows,
                    dictionary_stats: dictionary_stats, derge_titles: derge_titles,
                    aes_titles: aes_titles,
                    lemma_rollups: lemma_rollups, works: works, form_tables: form_tables,
                    century_words: century_words, century_terms: century_terms, passage_strata: passage_strata,
                    sign_search: sign_search, tier_runs: tier_runs, lemma_totals: lemma_totals,
                    findspot_texts: findspot_texts, source_words: source_words)
      end

      # A prepared reader table a load left behind: its builder +table+
      # label and what it lags (#behind).
      Behind = Data.define(:table, :detail)

      # The prepared reader tables that do not describe the library as it
      # stands — a load since the build changed a source they read (the
      # sync drops that source's stamp; readers then read it live, slower),
      # passages were filed past the tier runs' mark, or a table is not
      # built. Each is read from the table's own stamps, in a few small
      # reads. The lemma rollups, the century words and the lemma totals
      # are kept current by every sync itself and never read behind here.
      # +config+ (optional): where the form tables live, so their own
      # staleness test is read too.
      def behind(catalog:, config: nil)
        terms = century_terms_behind(catalog)
        [strata_behind(catalog), century_words_behind(catalog, terms), terms, tier_runs_behind(catalog),
         findspot_behind(catalog), (form_tables_behind(config) if config)].compact
      end

      # Refresh the tables +behind+ names, each by its own refresh (the
      # changed sources only where the builder can; whole otherwise).
      # Returns [[table, report line]].
      # The century words always run BEFORE the century terms (the terms'
      # stamps name the words' digests), and whenever either is behind.
      def refresh_behind!(catalog:, behind:, fulltext_path:, progress: nil, config: nil)
        tables = century_pair(behind.map(&:table))
        tables.map do |table|
          summary = case table
                    when "passage strata" then Store::PassageStrata.refresh!(catalog: catalog, progress: progress)
                    when "century words" then Store::CenturyWords.rebuild!(catalog: catalog,
                                                                           fulltext_path: fulltext_path)
                    when "century terms"
                      Store::CenturyTermWords.rebuild!(catalog: catalog, fulltext_path: fulltext_path)
                    when "tier runs" then Store::TierRuns.refresh!(catalog: catalog)
                    when "findspot texts" then Store::FindspotTexts.refresh!(catalog: catalog)
                    when "form tables" then config && form_tables!(config)
                    end
          [table, summary]
        end
      end

      # Either century table behind: both, the words right before the terms.
      CENTURY = ["century words", "century terms"].freeze

      def century_pair(tables)
        return tables unless tables.intersect?(CENTURY)

        at = tables.index { |table| CENTURY.include?(table) }
        rest = tables - CENTURY
        rest.insert([at, rest.size].min, *CENTURY)
      end

      # After a refresh: the sources the century terms still read as
      # changed since their build ([] when the table answers for all).
      def century_terms_left(catalog)
        return [] unless Store::CenturyTermWords.available?(catalog)

        slugs(catalog, (Store::CenturyTermWords.stale_sources(catalog) || {}).keys)
      end

      def form_tables!(config)
        Query::FormTables.ensure!(path: config.form_tables_path, canonical_dir: config.canonical_dir)
                         .merge(Query::PublishedFormLemma.ensure!(path: config.form_tables_path,
                                                                  canonical_dir: config.canonical_dir))
      end

      # The one line `nabu status` and `nabu health` print when a prepared
      # table is behind the library, or nil. Read from the stamps alone
      # (a changed source's dropped stamp key, the tier runs' mark, the
      # century terms' per-source states) — milliseconds, never the full
      # checksum read #behind makes. An unbuilt table says nothing here
      # (the rebuild builds it; its readers say so themselves).
      def behind_line(catalog, config: nil)
        return nil if catalog.nil?

        parts = quick_behind(catalog)
        forms = config && form_tables_behind(config)
        parts << "form tables (#{forms.detail})" if forms
        return nil if parts.empty?

        "prepared tables behind the library: #{parts.join(' · ')} — `bundle exec rake builders:behind` " \
          "refreshes them (readers meanwhile read those sources live, slower)"
      rescue Sequel::DatabaseError
        nil
      end

      def quick_behind(catalog)
        sources = catalog[:sources].select_map(:id)
        parts = []
        { "passage strata" => [Store::PassageStrata, :STAMPS], "findspot texts" => [Store::FindspotTexts, :STAMPS] }
          .each do |label, (builder, constant)|
          table = builder.const_get(constant)
          next unless builder.available?(catalog) && !catalog[table].empty?

          keys = catalog[table].where(Sequel.like(:key, "source:%")).select_map(:key)
          missing = sources.count { |id| !keys.include?("source:#{id}") }
          parts << "#{label} (#{missing} source#{'s' unless missing == 1})" if missing.positive?
        end
        stale = Store::CenturyTermWords.available?(catalog) ? Store::CenturyTermWords.stale_sources(catalog) : nil
        # the terms are stamped with the words: both are re-counted, words first
        parts << "century words and terms (#{stale.size} source#{'s' unless stale.size == 1})" if stale&.any?
        parts << "century words (not built)" if Store::CenturyWords.available?(catalog) &&
                                                !Store::CenturyWords.built?(catalog) &&
                                                Store::CenturyTermWords.available?(catalog) &&
                                                !catalog[Store::CenturyTermWords::TABLE].empty?
        snapshot = Store::TierRuns.snapshot(catalog)
        if snapshot.usable? && catalog[:passages].max(:id).to_i > snapshot.high_water.to_i
          parts << "tier runs (passages past the mark)"
        end
        parts
      end

      # The end of a changing sync: the prepared tables whose refresh
      # costs seconds are refreshed (findspot texts whole, the tier runs'
      # new passages filed, the lemma totals re-summed); the costly ones
      # (passage strata, century terms) stay marked behind for `rake
      # builders:behind`. Returns the labels refreshed.
      def refresh_cheap!(catalog:, fulltext_path:)
        done = []
        done << "findspot texts" if Store::FindspotTexts.available?(catalog) &&
                                    Store::FindspotTexts.refresh!(catalog: catalog)
        done << "tier runs" if Store::TierRuns.available?(catalog) && Store::TierRuns.refresh!(catalog: catalog)
        done << "lemma totals" if lemma_totals!(fulltext_path)
        done
      end

      def strata_behind(catalog)
        return Behind.new(table: "passage strata", detail: "no table (migrations pending)") unless
          Store::PassageStrata.available?(catalog)

        state = Store::PassageStrata.state(catalog)
        return Behind.new(table: "passage strata", detail: state.reason) unless state.ready
        return nil if state.stale.empty?

        Behind.new(table: "passage strata", detail: changed(state.stale.map(&:last)))
      end

      # The century words have no stamp of their own: they are behind when
      # not built, counted under the earlier placement rule, or when the
      # century terms read changed sources — the terms' stamps name each
      # source's century-words digest, so a terms build alone cannot clear
      # them until the words are current.
      def century_words_behind(catalog, terms)
        return nil unless Store::CenturyWords.available?(catalog)
        return Behind.new(table: "century words", detail: "not built") unless Store::CenturyWords.built?(catalog)
        unless Store::CenturyWords.placed?(catalog)
          return Behind.new(table: "century words", detail: "counted under the earlier century rule")
        end
        return nil if terms.nil?

        Behind.new(table: "century words", detail: "re-counted first: the century terms are stamped with them")
      end

      # The form tables' own test (Query::FormTables / PublishedFormLemma
      # #status): a lane built from another source state or code, or not
      # built where its source is held.
      def form_tables_behind(config)
        lanes = form_lane_states(config).reject { |_, state| %i[fresh no_source].include?(state) }
        return nil if lanes.empty?

        Behind.new(table: "form tables", detail: lanes.map { |lane, state| "#{lane} #{state}" }.join(", "))
      end

      def form_lane_states(config)
        args = { path: config.form_tables_path, canonical_dir: config.canonical_dir }
        Query::FormTables::LANES.keys.map { |lane| [lane, Query::FormTables.status(lane, **args)] } +
          Query::PublishedFormLemma::LANES.keys.map { |lane| ["#{lane} (published)", Query::PublishedFormLemma.status(lane, **args)] }
      end

      def century_terms_behind(catalog)
        return nil unless Store::CenturyTermWords.available?(catalog)

        stale = Store::CenturyTermWords.stale_sources(catalog)
        return Behind.new(table: "century terms", detail: "not built") if stale.nil?
        return nil if stale.empty?

        Behind.new(table: "century terms", detail: changed(slugs(catalog, stale.keys)))
      end

      def tier_runs_behind(catalog)
        snapshot = Store::TierRuns.snapshot(catalog)
        return Behind.new(table: "tier runs", detail: snapshot.reason) unless snapshot.usable?

        high = catalog[:passages].max(:id).to_i
        return nil if high <= snapshot.high_water.to_i

        Behind.new(table: "tier runs", detail: "passages filed past the last build's mark " \
                                               "(#{snapshot.high_water} → #{high})")
      end

      def findspot_behind(catalog)
        return nil unless Store::FindspotTexts.available?(catalog)

        stamped = Store::FindspotTexts.stamped(catalog)
        return Behind.new(table: "findspot texts", detail: "not built by the current code") if stamped.nil?

        ids = catalog[:sources].select_map(:id) - stamped
        ids.empty? ? nil : Behind.new(table: "findspot texts", detail: changed(slugs(catalog, ids)))
      end

      def changed(names)
        shown = names.first(8).join(", ")
        more = names.size > 8 ? " … and #{names.size - 8} more" : ""
        "#{names.size} source#{'s' unless names.size == 1} changed since the build: #{shown}#{more}"
      end

      def slugs(catalog, ids) = catalog[:sources].where(id: ids).order(:slug).select_map(:slug)

      # The totals of the live index's lemma-frequency table re-derived
      # (Store::LemmaFrequencies.rebuild_totals!): the row count, or nil
      # where no index file or no frequency table exists yet.
      def lemma_totals!(fulltext_path)
        return nil unless fulltext_path && File.file?(fulltext_path.to_s)

        fulltext = Store.connect_fulltext(fulltext_path.to_s)
        Store::LemmaFrequencies.rebuild_totals!(fulltext)
      ensure
        fulltext&.disconnect
      end
    end
  end
end
