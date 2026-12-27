# frozen_string_literal: true

require "digest"

require_relative "types"
require_relative "axes"
require_relative "passage_strata_check"
require_relative "../languages"
require_relative "../script_check"
require_relative "../timeline"
require_relative "../query/catalog_join"
require_relative "../query/language_aliases"
require_relative "../query/shelf_names"
require_relative "../query/date_basis"
require_relative "../store/passage_strata"

module Nabu
  module Export
    # `nabu export passages --stratum ...` (P145): a stratified,
    # reproducible passage sample — the corpus-linguistics design for a
    # thesis sample out of a library whose raw distribution is wildly
    # skewed (a handful of languages and centuries hold most passages).
    #
    # == Cells
    #
    # A cell is the tuple of the chosen strata, each NULL-honest (NULL is
    # its own cell, never dropped or guessed):
    #   language  the passage's stored language (the document's when unset)
    #   century   signed century index (Nabu::Timeline: -1 = 1st c. BCE) of
    #             the MIDPOINT of the document's exported envelope (the Axes
    #             primary row — the `documents --with-axes` envelope), on
    #             astronomical years so the missing year 0 cannot skew a
    #             BCE/CE-straddling midpoint (the lemma rollup's arithmetic);
    #             NULL = undated
    #   script    the dominant script of the passage's held bytes
    #             (ScriptCheck — the checker that polices ~script claims),
    #             a lowercased ISO 15924 tag; NULL when no script-bearing
    #             character appears
    #   source    the source slug
    #
    # == Allocation: equal per cell by default, argued
    #
    # Proportional allocation reproduces the library's skew — on this
    # corpus it is barely different from a simple random sample, and a
    # small cell (an under-attested language, an early century) gets zero
    # or one passage. A stratified sample is usually drawn to make cells
    # COMPARABLE, so the default is equal allocation: up to --per-cell N
    # (default 100) passages per cell, a cell smaller than N contributing
    # all of its passages. Every row carries its cell_population,
    # cell_sampled and weight = population / sampled (the inverse inclusion
    # probability), so population-level estimates stay one weighted sum
    # away. --proportional TOTAL is the other design: TOTAL passages split
    # across cells by population share (largest-remainder rounding, ties to
    # cell order).
    #
    # == Reproducible draw
    #
    # Selection is a bottom-k sample under a SEEDED hash order: each passage
    # ranks by sha256("<seed>:<urn>"), and a cell keeps its k lowest ranks.
    # Urns are stable across rebuilds, so the same seed over the same
    # library draws the same passages, independent of scan order — and a
    # proportional quota q ≤ k is the first q of the same order. Rows
    # stream cell by cell (cells in stratum order, NULL last), urn order
    # within a cell.
    #
    # == The prepared strata: the draw without a full scan
    #
    # When Store::PassageStrata is built and current, the cells, their
    # populations and the draw come from it: a cell is a union of its fine
    # cells, its pool the cap lowest seed-independent pool ranks over that
    # union (a uniform subset of the cell — the argument is in that
    # module's note), and the sample the quota lowest seeded ranks of the
    # pool. A cell under the cap is held whole, so its sample is exactly
    # the scan's; over the cap the sample is a different, equally uniform
    # draw.
    #
    # Sources changed since the build (a load, a re-dating, a replay) never
    # force the scan. Their prepared rows are left out, and their live
    # passages inside the command's scope are read by the scan's own
    # dataset and keys, each given the same pool rank and offered to its
    # cell's bottom-cap beside the current sources' pools. The bottom-cap of
    # a union is the bottom-cap of the union of its parts' bottom-caps, and
    # a changed source read whole is its own exact part — so each cell's
    # pool, population and draw are exactly what a build made now would
    # give (and, under the cap, exactly the scan's). A changed source the
    # --lang filter cannot reach (the per-source language counts name no
    # such code) is not read at all; past LIVE_CEILING in-scope passages
    # read live, the scan runs instead. Not built, built by other code, a
    # quota above the cap, or the ceiling: the full scan below runs, and
    # draw_note (the command's last line) says which and why, or names the
    # sources read live; the manifest notes carry "draw" either way.
    #
    # == OCR exclusion: the flag the catalog actually carries
    #
    # --exclude-ocr drops documents whose metadata declares OCR text —
    # metadata_json text_nature in OCR_NATURES, the label the scan-shelf
    # adapters (IaScanShelf: slavistics-pd, africa-pd, archiv-slav-phil,
    # analecta-hymnica; ndl-kotenseki; mdz-protestant) stamp on every document, and openiti on
    # the versions its metadata TSV flags uncorrected_OCR — plus "machine-htr", uncorrected
    # handwritten/print text recognition (noscemus: Transkribus, uncorrected per the record).
    # "htr-corrected" (grand-tour) is the HTR twin of corrected-ocr and rides through. Two further
    # text_nature labels are deliberately NON-excluding: "corrected-ocr"
    # (OCR the upstream states it corrected — madurai, eltec-srp, per
    # document where the header says so) and "ocr-origin" (OCR origin
    # declared, correction unstated — peshitta, madurai's one such file):
    # both ride through --exclude-ocr. Other OCR-derived text carries no
    # label at all, so --exclude-source SLUG,... is the explicit
    # complement, and the manifest echoes both.
    #
    # == Proofreading exclusion: the ProofreadPage levels already held
    #
    # --exclude-unproofread reads the ProofreadPage quality the wikisource
    # adapters record (export semantics only — no stamp of its own):
    # - document grain: metadata_json proofread.lowest_text_level (the
    #   IndexedWikisource family — the lowest level among the Page: pages
    #   the rendering transcluded that hold text). A document whose lowest
    #   level is 1, "Not proofread", is dropped whole: some of its text was
    #   never proofread, and the held data cannot say which passage.
    # - passage grain: passages.annotations_json quality on the sources in
    #   PAGE_QUALITY_SOURCES, whose passage IS one Page: page carrying its
    #   own level (ban-wikisource) — a level-1 page is dropped alone.
    # Levels 2–4 (problematic, proofread, validated) and text with no
    # ProofreadPage data at all ride through; the manifest notes count
    # what was dropped.
    #
    # Memory is the reservoirs (k urns per cell, text fetched only for the
    # winners); the scan is one keyset pass over the scoped passages.
    class PassageSample
      include Nabu::Query::CatalogJoin

      NAME = "passage_sample"
      SUMMARY = "A stratified, seeded passage sample: cells by language / century / script / source, equal " \
                "per-cell allocation (or proportional), each row with its cell population and weight"

      STRATA = %w[language century script source].freeze
      # const: the documented default cell quota (class note), not a corpus claim
      DEFAULT_PER_CELL = 100
      # The text_nature labels --exclude-ocr drops (class note); corrected-ocr
      # and ocr-origin are the labels it keeps.
      OCR_NATURES = %w[machine-ocr uncorrected-ocr machine-htr].freeze
      # ProofreadPage level 1 — "Not proofread" (class note).
      UNPROOFREAD_LEVEL = 1
      # Sources whose passage annotation "quality" is that page's own
      # ProofreadPage level (class note).
      PAGE_QUALITY_SOURCES = %w[ban-wikisource].freeze
      # const: the most in-scope passages a prepared draw reads live from the sources changed since the build
      LIVE_CEILING = 2_000_000
      # const: keyset page — one batched axis read per page, well under SQLite's variable cap
      PAGE_SIZE = 1_000

      COLUMNS = [
        Column.new(name: "urn", description: "the passage urn (stable across rebuilds)"),
        Column.new(name: "document_urn", description: "its document's urn"),
        Column.new(name: "source", description: "source slug"),
        Column.new(name: "language", description: "the passage's stored language (the document's when unset)"),
        Column.new(name: "century", description: "signed century index of the document envelope's midpoint " \
                                                 "(-1 = 1st c. BCE); NULL = undated"),
        Column.new(name: "script", description: "dominant script of the held text (lowercased ISO 15924); " \
                                                "NULL when none"),
        Column.new(name: "stratum", description: "the cell: the chosen strata as key=value, ';'-joined " \
                                                 "(null for an absent value)"),
        Column.new(name: "cell_population", description: "passages in scope in this cell"),
        Column.new(name: "cell_sampled", description: "passages drawn from this cell"),
        Column.new(name: "weight", description: "cell_population / cell_sampled — the inverse inclusion " \
                                                "probability, for population-level estimates"),
        Column.new(name: "license_class", description: "effective license class (document override, else source)"),
        Column.new(name: "text", description: "the passage text as stored")
      ].freeze

      Pick = Data.define(:rank, :urn, :values)

      def initialize(catalog:, strata:, per_cell: nil, proportional: nil, seed: 0, sources: nil, langs: nil,
                     exclude_sources: nil, exclude_ocr: false, exclude_unproofread: false, page_size: PAGE_SIZE,
                     live_ceiling: LIVE_CEILING)
        @catalog = catalog
        @strata = presence(strata) || []
        @per_cell = per_cell
        @proportional = proportional
        @seed = seed.to_i
        @sources = presence(sources)
        @langs = presence(langs)
        @exclude_sources = presence(exclude_sources)
        @exclude_ocr = exclude_ocr
        @exclude_unproofread = exclude_unproofread
        @page_size = page_size
        @live_ceiling = live_ceiling
        @stale_ids = []
        validate!
        @per_cell ||= DEFAULT_PER_CELL unless @proportional
        @notes = {}
      end

      def columns = COLUMNS

      def filters
        { "strata" => @strata, "allocation" => @proportional ? "proportional" : "per_cell",
          "per_cell" => @per_cell, "proportional" => @proportional, "seed" => @seed, "source" => @sources,
          "language" => @langs, "exclude_source" => @exclude_sources, "exclude_ocr" => @exclude_ocr,
          "exclude_unproofread" => @exclude_unproofread, "withdrawn" => "excluded" }
      end

      attr_reader :notes

      # How the last draw was made, in one line for the operator: from the
      # prepared strata, or by the full scan and why.
      attr_reader :draw_note

      def each_row(license_classes: nil)
        prepared = prepared_draw(license_classes)
        counts, quotas, reservoirs = prepared || scanned_draw(license_classes)
        picks = quotas.sort_by { |cell, _| cell_order(cell) }.flat_map do |cell, quota|
          reservoirs.fetch(cell, []).first(quota).sort_by(&:urn).map { |pick| [cell, pick] }
        end
        if prepared
          record_prepared_notes(counts, license_classes, picks.size)
        else
          record_notes(counts, license_classes, picks.size)
        end
        @notes["draw"] = prepared ? "prepared strata" : "full scan"
        details = fetch_details(picks.map { |_cell, pick| pick.urn })
        envelopes = drawn_envelopes(details)
        picks.each do |cell, pick|
          yield build(cell, pick, details.fetch(pick.urn), envelopes, counts.fetch(cell), quotas.fetch(cell))
        end
      end

      private

      def presence(list)
        list = Array(list).map(&:to_s).map(&:strip).reject(&:empty?).uniq
        list.empty? ? nil : list
      end

      def validate!
        raise Error, "give at least one stratum (#{STRATA.join(', ')})" if @strata.empty?

        unknown = @strata - STRATA
        raise Error, "unknown stratum #{unknown.first.inspect} (choose from #{STRATA.join(', ')})" unless unknown.empty?
        raise Error, "choose either --per-cell or --proportional, not both" if @per_cell && @proportional

        [[@per_cell, "--per-cell"], [@proportional, "--proportional"]].each do |value, flag|
          raise Error, "#{flag} must be a positive whole number" if value && (!value.is_a?(Integer) || value < 1)
        end
        validate_sources!
      end

      def validate_sources!
        wanted = (@sources || []) + (@exclude_sources || [])
        return if wanted.empty?

        known = @catalog[:sources].order(:slug).select_map(:slug)
        unknown = wanted - known
        return if unknown.empty?

        # The nearest held names, never the whole library (ShelfNames).
        raise Error, Query::ShelfNames.new(catalog: @catalog).unknown_message(unknown.first, kinds: %i[source])
      end

      def scanned_draw(license_classes)
        counts, reservoirs = scan(license_classes)
        [counts, quotas_for(counts), reservoirs]
      end

      def quotas_for(counts)
        @proportional ? proportional_quotas(counts) : counts.to_h { |cell, n| [cell, [n, @per_cell].min] }
      end

      # The draw from the prepared strata (class note "The prepared
      # strata"): [counts, quotas, reservoirs], or nil when they cannot
      # answer — not built, built by other code, a quota above their
      # per-cell cap, or more than the live ceiling to read from the sources
      # changed since the build — with the reason in draw_note.
      def prepared_draw(license_classes)
        state = Store::PassageStrata.quick_state(@catalog)
        return scan_because("#{state.reason} (`rake builders:passage_strata` builds them)") unless state.ready

        slugs = @catalog[:sources].to_hash(:id, :slug)
        stale = state.stale.map(&:first)
        groups = fine_cells(license_classes, stale).group_by { |row| fine_values(row, slugs).values_at(*@strata) }
        counts = Hash.new(0)
        groups.each { |cell, rows| counts[cell] += rows.sum { |row| row[:population] } }
        live = live_read(state, license_classes)
        unless live
          return scan_because("the sources changed since the build hold more than #{@live_ceiling} passages " \
                              "in scope (#{state.stale.filter_map(&:last).join(', ')})")
        end

        live_counts, live_pools, read = live
        live_counts.each { |cell, n| counts[cell] += n }
        quotas = quotas_for(counts)
        largest = quotas.values.max.to_i
        if largest > state.cap
          return scan_because("a cell's quota of #{largest} is above the #{state.cap} passages the prepared " \
                              "strata keep per cell")
        end

        @draw_note = "drawn from the prepared strata (up to #{state.cap} passages kept per cell)"
        @draw_note += "; read live, changed since the build: #{read.join(', ')}" unless read.empty?
        @pool_cap = state.cap
        @stale_ids = stale
        reservoirs = counts.keys.to_h do |cell|
          [cell, pool_picks(groups.fetch(cell, []), live_pools.fetch(cell, []), quotas.fetch(cell), state.cap, slugs)]
        end
        [counts, quotas, reservoirs]
      end

      def scan_because(reason)
        @draw_note = "drawn by reading every passage in scope: #{reason}"
        nil
      end

      # The fine cells in scope, the changed sources' left out: every filter
      # of the command is a key of the prepared cells.
      def fine_cells(license_classes, stale)
        dataset = @catalog[Store::PassageStrata::CELLS]
        dataset = dataset.where(source_id: source_ids(@sources)) if @sources
        dataset = dataset.exclude(source_id: source_ids(@exclude_sources)) if @exclude_sources
        dataset = dataset.exclude(source_id: stale) unless stale.empty?
        dataset = dataset.where(language: lang_codes) if @langs
        dataset = dataset.where(license_class: license_classes) if license_classes
        dataset = dataset.where(ocr: false) if @exclude_ocr
        dataset = dataset.where(unproofread_document: false, unproofread_page: false) if @exclude_unproofread
        dataset.all
      end

      def lang_codes = @langs.flat_map { |code| Query::LanguageAliases.variants(code) }

      def source_ids(slugs) = @catalog[:sources].where(slug: slugs).select_map(:id)

      def fine_values(row, slugs)
        { "language" => row[:language], "source" => slugs[row[:source_id]], "century" => row[:century],
          "script" => row[:script] }
      end

      # The sources changed since the build, read live within the command's
      # scope by the scan's own dataset and keys: [counts per cell, the cap
      # lowest pool ranks per cell, the slugs read] — nil past the ceiling.
      # A changed source the language filter cannot reach costs one indexed
      # lookup in the per-source language counts.
      def live_read(state, license_classes)
        ids = live_sources(state)
        return [{}, {}, []] if ids.empty?

        counts = Hash.new(0)
        pools = Hash.new { |hash, cell| hash[cell] = [] }
        total = 0
        page = []
        take = lambda do
          envelopes = Axes.by_document(@catalog, page.map { |row| row[:document_id] }.uniq)
          page.each do |row|
            values = { "language" => row[:language], "source" => row[:source],
                       "century" => century(envelopes[row[:document_id]]),
                       "script" => ScriptCheck.dominant_tag(row[:live_text].to_s) }
            cell = @strata.map { |name| values[name] }
            counts[cell] += 1
            Store::PassageStrata.offer(pools[cell],
                                       [Store::PassageStrata.pool_rank(row[:urn]), row[:urn], values], state.cap)
          end
          page = []
        end
        dataset = scoped(license_classes).where(Sequel[:documents][:source_id] => ids)
                                         .select_append(Sequel[:passages][:text].as(:live_text))
        dataset.each do |row|
          return nil if (total += 1) > @live_ceiling

          page << row
          take.call if page.size >= @page_size
        end
        take.call
        [counts, pools, @catalog[:sources].where(id: ids).order(:slug).select_map(:slug)]
      end

      # The changed sources the command's source and language filters can
      # reach (a vanished source holds nothing to read).
      def live_sources(state)
        ids = state.stale.select { |_id, slug| slug }.map(&:first)
        ids &= source_ids(@sources) if @sources
        ids -= source_ids(@exclude_sources) if @exclude_sources
        return ids unless @langs && !ids.empty? && @catalog.table_exists?(:source_stats_languages)

        stats = @catalog[:source_stats_languages].where(source_id: ids)
        counted = stats.distinct.select_map(:source_id)
        reach = stats.where(language: lang_codes).exclude(documents: 0, passages: 0).distinct.select_map(:source_id)
        ids.select { |id| reach.include?(id) || !counted.include?(id) }
      end

      # One cell's draw: the cap lowest pool ranks over its fine cells and
      # its live-read passages (the union's own bottom-cap, a uniform subset
      # of the cell), then the quota lowest seeded ranks among them.
      def pool_picks(rows, live, quota, cap, slugs)
        by_id = rows.to_h { |row| [row[:id], row] }
        pool = by_id.keys.each_slice(@page_size).flat_map do |ids|
          @catalog[Store::PassageStrata::POOL].where(cell_id: ids).order(:pool_rank, :urn).limit(cap)
                                              .select_map(%i[pool_rank urn cell_id])
                                              .map do |rank, urn, cell_id|
            [rank, urn,
             fine_values(by_id.fetch(cell_id), slugs)]
          end
        end
        picks = (pool + live).min_by(cap) { |rank, urn, _values| [rank, urn] }.map do |_pool_rank, urn, values|
          Pick.new(rank: rank(urn), urn: urn, values: values)
        end
        picks.min_by(quota) { |pick| [pick.rank, pick.urn] }
      end

      # The manifest notes from the prepared tables for the current sources
      # and the scan's own queries for the changed ones: the same counts,
      # scoped the same way (sources, licence).
      def record_prepared_notes(counts, license_classes, sampled)
        @notes = { "population" => counts.values.sum, "cells" => counts.size, "sampled" => sampled,
                   "pool_cap" => @pool_cap }
        documents = prepared_note_scope(@catalog[Store::PassageStrata::DOCUMENTS], license_classes)
        changed = @stale_ids.empty? ? nil : @stale_ids
        if @exclude_ocr
          @notes["ocr_documents_excluded"] =
            documents.sum(:ocr).to_i + (changed ? ocr_documents(license_classes, changed) : 0)
        end
        return unless @exclude_unproofread

        @notes["unproofread_documents_excluded"] =
          documents.sum(:unproofread).to_i + (changed ? unproofread_documents(license_classes, changed) : 0)
        pages = @catalog[Store::PassageStrata::CELLS].where(unproofread_page: true, unproofread_document: false)
        @notes["unproofread_pages_excluded"] =
          prepared_note_scope(pages, license_classes).sum(:population).to_i +
          (changed ? unproofread_pages(license_classes, changed) : 0)
      end

      def prepared_note_scope(dataset, license_classes)
        dataset = dataset.where(source_id: source_ids(@sources)) if @sources
        dataset = dataset.exclude(source_id: source_ids(@exclude_sources)) if @exclude_sources
        dataset = dataset.exclude(source_id: @stale_ids) unless @stale_ids.empty?
        dataset = dataset.where(license_class: license_classes) if license_classes
        dataset
      end

      # The one pass: cell populations and a bottom-k reservoir per cell (k
      # = the per-cell quota, or TOTAL under --proportional — any quota is a
      # prefix of the same order). ONE statement streams the scope in the
      # order the indexes give it: a reservoir keeps the lowest ranks
      # whatever order the passages arrive in (ties broken by urn), so no
      # sort is needed — and a keyset page ordered by urn made SQLite gather
      # and sort the whole scope again for every page (quadratic: a Latin
      # sample, eleven million passages, ran past a quarter of an hour).
      # Rows are handled a page at a time, so each page's envelopes are one
      # batched read.
      def scan(license_classes)
        counts = Hash.new(0)
        reservoirs = Hash.new { |hash, cell| hash[cell] = [] }
        capacity = @per_cell || @proportional
        page = []
        take = lambda do
          envelopes = century_needed? ? Axes.by_document(@catalog, page.map { |row| row[:document_id] }.uniq) : {}
          page.each do |row|
            values = stratum_values(row, envelopes)
            cell = @strata.map { |stratum| values[stratum] }
            counts[cell] += 1
            offer(reservoirs[cell], Pick.new(rank: rank(row[:urn]), urn: row[:urn], values: values), capacity)
          end
          page = []
        end
        scoped(license_classes).each do |row|
          page << row
          take.call if page.size >= @page_size
        end
        take.call
        [counts, reservoirs]
      end

      def scoped(license_classes)
        passages = Sequel[:passages]
        documents = Sequel[:documents]
        dataset = @catalog[:passages].join(:documents, id: passages[:document_id])
                                     .join(:sources, id: documents[:source_id])
                                     .where(passages[:withdrawn] => false, documents[:withdrawn] => false)
        dataset = dataset.where(Sequel[:sources][:slug] => @sources) if @sources
        dataset = dataset.exclude(Sequel[:sources][:slug] => @exclude_sources) if @exclude_sources
        dataset = lang_scoped(dataset) if @langs
        dataset = dataset.where(license_expr => license_classes) if license_classes
        dataset = dataset.where(not_ocr) if @exclude_ocr
        dataset = dataset.where(proofread_document).where(proofread_page) if @exclude_unproofread
        dataset.select(passages[:urn].as(:urn), passages[:document_id].as(:document_id),
                       language_expr.as(:language), Sequel[:sources][:slug].as(:source),
                       *(script_needed? ? [passages[:text].as(:text)] : []))
      end

      # The coalesced language test decides membership; the OR beside it is
      # a necessary condition the planner can answer from the two language
      # indexes (the passage's own code, or a document carrying the code),
      # so a small language's keyset pages read its passages only instead
      # of walking every passage of the library once per page.
      def lang_scoped(dataset)
        codes = @langs.flat_map { |code| Nabu::Query::LanguageAliases.variants(code) }
        documents = @catalog[:documents].where(language: codes).select(:id)
        dataset.where(language_expr => codes)
               .where(Sequel.|({ Sequel[:passages][:language] => codes },
                               { Sequel[:passages][:document_id] => documents }))
      end

      def language_expr = Sequel.function(:coalesce, Sequel[:passages][:language], Sequel[:documents][:language])

      def text_nature = Sequel.function(:json_extract, Sequel[:documents][:metadata_json], "$.text_nature")

      def not_ocr = Sequel.|({ text_nature => nil }, Sequel.~(text_nature => OCR_NATURES))

      def lowest_text_level
        Sequel.function(:json_extract, Sequel[:documents][:metadata_json], "$.proofread.lowest_text_level")
      end

      # NULL-safe (coalesced): a page with no recorded level must not turn
      # the negated test NULL and vanish.
      def page_quality
        Sequel.function(:coalesce, Sequel.function(:json_extract, Sequel[:passages][:annotations_json], "$.quality"),
                        -1)
      end

      def proofread_document = Sequel.|({ lowest_text_level => nil }, Sequel.~(lowest_text_level => UNPROOFREAD_LEVEL))

      def unproofread_page
        Sequel.&({ Sequel[:sources][:slug] => PAGE_QUALITY_SOURCES }, { page_quality => UNPROOFREAD_LEVEL })
      end

      def proofread_page = Sequel.~(unproofread_page)

      def century_needed? = @strata.include?("century")

      def script_needed? = @strata.include?("script")

      def stratum_values(row, envelopes)
        values = { "language" => row[:language], "source" => row[:source] }
        values["century"] = century(envelopes[row[:document_id]]) if century_needed?
        values["script"] = ScriptCheck.dominant_tag(row[:text].to_s) if script_needed?
        values
      end

      # The envelope midpoint's signed century (class note) — the rule the
      # prepared strata file every passage by (Query::DateBasis.century).
      def century(axes) = Query::DateBasis.century(axes&.not_before, axes&.not_after)

      def rank(urn) = Digest::SHA256.hexdigest("#{@seed}:#{urn}")[0, 16].to_i(16)

      # Keep +reservoir+ the +capacity+ lowest-ranked picks, sorted by rank
      # and then urn — so the picks never depend on the order of arrival.
      def offer(reservoir, pick, capacity)
        key = [pick.rank, pick.urn]
        return if reservoir.size >= capacity && (key <=> [reservoir.last.rank, reservoir.last.urn]) >= 0

        at = reservoir.bsearch_index { |held| ([held.rank, held.urn] <=> key).positive? } || reservoir.size
        reservoir.insert(at, pick)
        reservoir.pop if reservoir.size > capacity
      end

      # Largest remainder: floor of each exact share, the leftover seats to
      # the largest fractional parts (ties in cell order); never above a
      # cell's population.
      def proportional_quotas(counts)
        population = counts.values.sum
        return {} if population.zero?

        total = [@proportional, population].min
        exact = counts.to_h { |cell, n| [cell, Rational(total * n, population)] }
        quotas = exact.transform_values(&:floor)
        leftover = total - quotas.values.sum
        exact.sort_by { |cell, share| [-(share - share.floor), cell_order(cell)] }.first(leftover)
             .map(&:first).each { |cell| quotas[cell] += 1 }
        quotas
      end

      def cell_order(cell) = cell.map { |value| value.nil? ? [1, ""] : [0, value] }

      def record_notes(counts, license_classes, sampled)
        @notes = { "population" => counts.values.sum, "cells" => counts.size, "sampled" => sampled }
        @notes["ocr_documents_excluded"] = ocr_documents(license_classes) if @exclude_ocr
        return unless @exclude_unproofread

        @notes["unproofread_documents_excluded"] = unproofread_documents(license_classes)
        @notes["unproofread_pages_excluded"] = unproofread_pages(license_classes)
      end

      def unproofread_documents(license_classes, only = nil)
        documents = Sequel[:documents]
        dataset = @catalog[:documents].join(:sources, id: documents[:source_id])
                                      .where(documents[:withdrawn] => false, lowest_text_level => UNPROOFREAD_LEVEL)
        note_scope(dataset, license_classes, only).count
      end

      # Level-1 pages on the page-grain sources, outside documents already
      # dropped whole.
      def unproofread_pages(license_classes, only = nil)
        dataset = @catalog[:passages].join(:documents, id: Sequel[:passages][:document_id])
                                     .join(:sources, id: Sequel[:documents][:source_id])
                                     .where(Sequel[:passages][:withdrawn] => false,
                                            Sequel[:documents][:withdrawn] => false)
                                     .where(unproofread_page).where(proofread_document)
        note_scope(dataset, license_classes, only).count
      end

      # +only+: source ids to restrict to (the changed sources a prepared
      # draw reads live).
      def note_scope(dataset, license_classes, only = nil)
        dataset = dataset.where(Sequel[:documents][:source_id] => only) if only
        dataset = dataset.where(Sequel[:sources][:slug] => @sources) if @sources
        dataset = dataset.exclude(Sequel[:sources][:slug] => @exclude_sources) if @exclude_sources
        dataset = dataset.where(license_expr => license_classes) if license_classes
        dataset
      end

      def ocr_documents(license_classes, only = nil)
        documents = Sequel[:documents]
        dataset = @catalog[:documents].join(:sources, id: documents[:source_id])
                                      .where(documents[:withdrawn] => false, text_nature => OCR_NATURES)
        note_scope(dataset, license_classes, only).count
      end

      # { urn => row } — document urn, effective license and text for the
      # drawn passages only, one batched read per page of urns.
      def fetch_details(urns)
        urns.each_slice(@page_size).with_object({}) do |slice, out|
          @catalog[:passages].join(:documents, id: Sequel[:passages][:document_id])
                             .join(:sources, id: Sequel[:documents][:source_id])
                             .where(Sequel[:passages][:urn] => slice)
                             .select(Sequel[:passages][:urn].as(:urn), Sequel[:passages][:text].as(:text),
                                     Sequel[:documents][:urn].as(:document_urn), license_expr.as(:license_class),
                                     Sequel[:passages][:document_id].as(:document_id))
                             .each { |row| out[row[:urn]] = row }
        end
      end

      # The drawn documents' envelopes, for the century column when century
      # is not a stratum (the scan read none).
      def drawn_envelopes(details)
        return {} if century_needed?

        ids = details.values.map { |row| row[:document_id] }.uniq
        ids.each_slice(@page_size).with_object({}) { |slice, out| out.merge!(Axes.by_document(@catalog, slice)) }
      end

      def build(cell, pick, detail, envelopes, population, sampled)
        values = pick.values
        script = values.fetch("script") { ScriptCheck.dominant_tag(detail[:text].to_s) }
        century = values.fetch("century") { century(envelopes[detail[:document_id]]) }
        stratum = @strata.zip(cell).map { |name, value| "#{name}=#{value.nil? ? 'null' : value}" }.join(";")
        Row.new(values: [pick.urn, detail[:document_urn], values["source"], values["language"], century, script,
                         stratum, population, sampled, (population.to_f / sampled).round(6),
                         detail[:license_class], detail[:text]],
                draws: [[values["source"], detail[:license_class]]])
      end
    end
  end
end
