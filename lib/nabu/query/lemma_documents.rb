# frozen_string_literal: true

require_relative "catalog_join"
require_relative "language_aliases"
require_relative "../store/indexer"
require_relative "../store/lemma_rollup"
require_relative "date_basis"
require_relative "../timeline"

module Nabu
  module Query
    # The document-first read behind a lemma search under document filters
    # (a date window, --date-basis, --place, --kind, a document facet,
    # --lect, --script, --within) and behind the date order (`search
    # --lemma … --sort date`, `lemma FORM --earliest N`).
    #
    # == Why document-first (measured on the live library, 2026-12-23)
    #
    # The lemma index (fulltext.sqlite3) holds passage ids and no
    # document; dates, places and kinds hang off documents in the catalog.
    # Mapping a lemma's attestations to their documents one passage at a
    # time is a primary-key read of the passages table, whose rows carry
    # the text and the annotations: 0.7–1.0 s warm (up to 2.8 s cold) for
    # the 53,000–70,000 Greek attestations of ἀνήρ, θεός, λόγος, πόλις on
    # the 181 GB catalog. The other way round costs 0.15–0.3 s for the same
    # lemmas under a date window, the count included: the lemma rollup
    # (Store::LemmaRollup) names the few sources holding the lemma, the
    # documents of those sources are filtered at document grain (the
    # source-id index, then one correlated read of each document's axis
    # rows), and the surviving documents' passage ids come off the covering
    # (document_id, sequence) index — never the passage rows. Intersected
    # with the lemma's attestation ids (one read of the lemma postings
    # index), that is the candidate set; only the page's passages are then
    # read for their text, through the full catalog filter. (Measured
    # 2026-12-23; the passage-language trap CatalogJoin::IdListProbes
    # notes cost far more than either order — 3.5 s for λόγος, 8 s for
    # λέγω — before it was closed.)
    #
    # The rollup is trusted only when it covers the lemma: the sum of its
    # attestations for the folded forms must equal the lemma index's row
    # count for the same forms, languages and tiers (both are one indexed
    # read). Otherwise — no rollup, an unbuilt one, or one a sync has not
    # yet refreshed — #sources answers nil and the caller takes the
    # passage-by-passage walk, which is slower and always right.
    #
    # == The date order
    #
    # A document's century is the lemma card's: Store::LemmaRollup's
    # envelope midpoint, read through the rollup's own SQL for the
    # documents at hand, so `lemma --earliest` begins in the century the
    # card names first. Within a century, documents order by their
    # primary dated row (DateBasis's rule — the row `nabu show` renders,
    # whose bounds and class each hit prints), then by id; passages by id.
    # A document the timeline does not date sorts after every dated one.
    class LemmaDocuments
      include CatalogJoin

      # One document's place in the date order: the rollup century (nil =
      # undated), and the primary dated row's bounds and class for display.
      DocumentDate = Data.define(:document_id, :century, :not_before, :not_after, :date_class) do
        def dated? = !century.nil?

        def span = Nabu::Timeline.format_span(not_before, not_after)
      end

      # The tiers the rollup counts (the equivalence tier is not an
      # attestation and stays out of it).
      ROLLUP_TIERS = Store::LemmaRollup::GRADES

      # const: engine knob — document ids per catalog read (well under
      # SQLite's bound-variable limit)
      DOCUMENT_SLICE = 2_000

      def initialize(catalog:, fulltext:)
        @catalog = catalog
        @fulltext = fulltext
      end

      # The source ids holding +variants+ (folded lemma keys) in
      # +languages+ (stored codes, nil = every language) under the rollup
      # tiers — gold only when +gold_only+ — or nil when the rollup does not
      # cover the lemma (class note).
      def sources(variants, languages:, gold_only:)
        return nil unless @catalog.table_exists?(Store::LemmaRollup::LEMMA_TABLE)

        tiers = gold_only ? [Store::Indexer::GOLD_TIER] : ROLLUP_TIERS
        rollup = @catalog[Store::LemmaRollup::LEMMA_TABLE].where(lemma: variants, grade: tiers)
        rollup = rollup.where(language: languages) if languages
        index = @fulltext[Store::Indexer::LEMMA_TABLE].where(lemma_folded: variants, tier: tiers)
        index = index.where(language: languages) if languages
        return nil unless rollup.sum(:occurrences).to_i == index.count

        rollup.distinct.select_map(:source_id)
      end

      # The ids of the live documents of +source_ids+ passing the
      # document-grain conjuncts of +filters+ (CatalogJoin#visible_documents).
      def documents(source_ids, filters)
        return [] if source_ids.empty?

        visible_documents(**filters).where(Sequel[:documents][:source_id] => source_ids)
                                    .select_map(Sequel[:documents][:id])
      end

      # The documents of +passage_ids+ that pass the document-grain
      # conjuncts — a primary-key read per passage, for the few
      # attestations the rollup does not count (the equivalence tier).
      def documents_of(passage_ids, filters)
        return [] if passage_ids.empty?

        passage_ids.each_slice(DOCUMENT_SLICE).flat_map do |slice|
          visible_documents(**filters)
            .where(Sequel[:documents][:id] => @catalog[:passages].where(id: slice).select(:document_id))
            .select_map(Sequel[:documents][:id])
        end.uniq
      end

      # { passage_id => document_id } for the passages of +document_ids+
      # that are in +wanted+ (a Set of passage ids) — read off the covering
      # (document_id, sequence) index, never the passage rows.
      #
      # A document's passages are nearly always one run of ids (loaded
      # together): one grouped row per document gives its lowest and
      # highest id and its count, and where the run is whole (count =
      # span) the wanted ids inside it are taken from the sorted wanted
      # list by binary search, with no id read one by one. A document whose
      # ids interleave with another's is read id by id: its ids
      # comma-joined (group_concat over the same index range — a row per
      # passage would allocate a Ruby hash for each of hundreds of
      # thousands of passages). The undated documents of `sum` (53,000,
      # 2.3 million passages): 0.8 s by ids, 0.2 s by runs (2026-12-28).
      def passages_in(document_ids, wanted)
        sorted = sorted_ids(wanted)
        scattered = []
        found = document_ids.each_slice(DOCUMENT_SLICE).with_object({}) do |slice, map|
          id_runs(slice).each do |row|
            next scattered << row[:document_id] unless row[:high] - row[:low] + 1 == row[:n]

            take_run(sorted, row[:low], row[:high]) { |id| map[id] = row[:document_id] }
          end
        end
        scattered.each_slice(DOCUMENT_SLICE) { |slice| scattered_passages(slice, wanted, found) }
        found
      end

      # The signed rollup century of each dated one of +document_ids+
      # ({ document_id => century }; an undated document has no key).
      def centuries(document_ids)
        document_ids.each_slice(DOCUMENT_SLICE).with_object({}) do |slice, centuries|
          Store::LemmaRollup.document_dates(@catalog, documents: slice).each do |row|
            centuries[row[:document_id]] = row[:century]
          end
        end
      end

      # +document_ids+ as DocumentDate values in the date order (class
      # note): the dated ones first, oldest first, then the undated ones.
      def in_date_order(document_ids) = date_slices(document_ids).flat_map(&:itself)

      # The lowest century each dated one of +document_ids+ can fall in
      # ({ document_id => century }; an undated document has no key) — a
      # floor read without the envelope rule's arithmetic, so a date order
      # need not date every document before it serves the oldest few.
      #
      # The floor is the century of the least bound among the document's
      # dated document-grain rows (each row's lesser bound, one bound
      # standing for both when the other is absent). Two facts make it
      # exact for its use (pinned by test over every row shape):
      # - its keys are #centuries' keys. The envelope (LemmaRollup
      #   .document_dates) leaves a dated row out only when another dated
      #   row stays — a silver estimate or an unlabelled row only beside an
      #   upstream dated row, a print edition's year only beside a dated
      #   text row, which is upstream itself — so a document dates exactly
      #   when it has a dated document-grain row;
      # - it is never above the century: the envelope's two ends are bounds
      #   of those rows, so neither is below the least bound, and the
      #   midpoint and its century only rise with them.
      # On the live library (2026-12-30) the floors of `sum`'s 367,000
      # Latin documents read in about a third of the time of their
      # centuries.
      def century_floors(document_ids)
        least = Sequel.function(:min, Sequel.function(:min, Sequel.function(:coalesce, :not_before, :not_after),
                                                      Sequel.function(:coalesce, :not_after, :not_before)))
        dated = Sequel.|(Sequel.~(not_before: nil), Sequel.~(not_after: nil))
        century = Hash.new { |memo, year| memo[year] = century_of_year(year) }
        document_ids.each_slice(DOCUMENT_SLICE).with_object({}) do |slice, floors|
          @catalog[:document_axes].where(passage_seq_from: nil, document_id: slice).where(dated)
                                  .group(:document_id).select_hash(:document_id, least.as(:least))
                                  .each { |id, year| floors[id] = century[year] }
        end
      end

      # The date order of +document_ids+ (#in_date_order) as slices of
      # +size+ DocumentDate values, read as they are taken: a century's
      # primary dated rows are read only when the order reaches it, so a
      # reader that wants the earliest few documents of a lemma held in
      # 200,000 does not date-sort them all. Nor does it date them all:
      # documents are dated a floor at a time (#century_floors), oldest
      # floor first, and a century is served once no document left undated
      # can fall in it. +floors+ is #century_floors' map when the caller has
      # read it already; +centuries+ (#centuries' map) dates them all
      # instead — the same order.
      def date_slices(document_ids, size: DOCUMENT_SLICE, centuries: nil, floors: nil)
        return to_enum(:date_slices, document_ids, size: size, centuries: centuries, floors: floors) unless block_given?

        buffer = []
        floors ||= century_floors(document_ids) unless centuries
        lost = []
        groups = centuries ? century_groups(document_ids, centuries) : floored_groups(floors, lost)
        groups.each do |century, ids|
          buffer.concat(dated_in_order(ids, century))
          yield buffer.shift(size) while buffer.size >= size
        end
        dated = centuries || floors
        (document_ids.reject { |id| dated.key?(id) } + lost).sort.each_slice(size) do |ids|
          buffer.concat(undated_dates(ids))
          yield buffer.shift(size) while buffer.size >= size
        end
        yield buffer unless buffer.empty?
      end

      private

      # [century, document ids] pairs, oldest century first, from a whole
      # century map.
      def century_groups(document_ids, centuries)
        document_ids.select { |id| centuries.key?(id) }.group_by { |id| centuries.fetch(id) }.sort_by(&:first)
      end

      # [century, document ids] pairs, oldest century first, dating the
      # documents one floor at a time (#date_slices). A floored document
      # the envelope does not date (none, by #century_floors' note) joins
      # +lost+, served with the undated.
      def floored_groups(floors, lost)
        return to_enum(:floored_groups, floors, lost) unless block_given?

        by_floor = Hash.new { |hash, key| hash[key] = [] }
        floors.each { |id, floor| by_floor[floor] << id }
        pending = Hash.new { |hash, key| hash[key] = [] }
        by_floor.keys.sort.each do |floor|
          while (oldest = pending.keys.min) && oldest < floor
            yield oldest, pending.delete(oldest)
          end
          ids = by_floor.fetch(floor)
          dated = centuries(ids)
          ids.each { |id| dated.key?(id) ? pending[dated.fetch(id)] << id : lost << id }
        end
        pending.keys.sort.each { |century| yield century, pending.fetch(century) }
      end

      # A year's century as the rollup counts it (LemmaRollup: astronomical
      # year, then the signed century index; a single year is its own
      # midpoint).
      def century_of_year(year)
        mid = year.negative? ? year + 1 : year
        mid.positive? ? (mid + 99) / 100 : -((100 - mid) / 100)
      end

      # One century's documents in the order within it (class note).
      def dated_in_order(ids, century)
        primary = primary_in_slices(ids)
        ids.map { |id| document_date(id, century, primary[id]) }
           .sort_by { |date| [date.not_before || date.not_after || 0, date.document_id] }
      end

      # Undated documents keep any primary row they hold, for display.
      def undated_dates(ids)
        primary = primary_in_slices(ids)
        ids.map { |id| document_date(id, nil, primary[id]) }
      end

      def primary_in_slices(ids)
        ids.each_slice(DOCUMENT_SLICE).with_object({}) { |slice, rows| rows.merge!(primary_rows(slice)) }
      end

      # One row per document of +slice+: its lowest and highest passage id
      # and its passage count, off the covering index.
      def id_runs(slice)
        @catalog[:passages].where(document_id: slice).group(:document_id)
                           .select(:document_id, Sequel.function(:min, :id).as(:low),
                                   Sequel.function(:max, :id).as(:high), Sequel.function(:count, :id).as(:n))
      end

      # The ids of +sorted+ from +low+ to +high+, each yielded.
      def take_run(sorted, low, high)
        index = sorted.bsearch_index { |id| id >= low } or return
        while index < sorted.size && (id = sorted[index]) <= high
          yield id
          index += 1
        end
      end

      def scattered_passages(slice, wanted, found)
        @catalog[:passages].where(document_id: slice).group(:document_id)
                           .select(:document_id, Sequel.function(:group_concat, :id).as(:ids))
                           .each do |row|
          row[:ids].to_s.split(",").each do |text|
            id = text.to_i
            found[id] = row[:document_id] if wanted.include?(id)
          end
        end
      end

      # +wanted+ as a sorted array, kept for the set last asked about (a
      # date-ordered run asks about the same set slice after slice).
      def sorted_ids(wanted)
        return @sorted_ids if @sorted_for.equal?(wanted) && @sorted_ids.size == wanted.size

        @sorted_for = wanted
        @sorted_ids = wanted.to_a.sort
      end

      # { document_id => its primary dated row } — document grain, at least
      # one bound, the least (DateBasis.rank, coalesce(not_before,
      # not_after), id): the DateBasis class note's rule.
      def primary_rows(document_ids) = DateBasis.primary_rows(@catalog, document_ids)

      def document_date(id, century, row)
        DocumentDate.new(document_id: id, century: century, not_before: row&.dig(:not_before),
                         not_after: row&.dig(:not_after), date_class: row && (row[:date_class] || DateBasis::ARTIFACT))
      end
    end
  end
end
