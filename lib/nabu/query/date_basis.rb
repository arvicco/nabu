# frozen_string_literal: true

require_relative "../errors"
require_relative "../store/century_placement"

module Nabu
  module Query
    # The date-basis vocabulary (P122-1): what a timeline row's envelope is
    # a date OF, as document_axes.date_class stores it (migration 034;
    # required on every row since migration 058). "artifact" — what every
    # row an extractor mints without a class stores — is the source's own
    # artifact/typed date (a findspot dating, a manuscript origDate; a
    # catalog that predates 058 still holds NULL for it, and every reader
    # coalesces); "composition" is the work's own date or attributed era
    # (the aggressive-mining law's own labeled class); "lifetime" is the
    # author's life span — it bounds the work and is never shown as its
    # composition; "attributed" is a
    # date of the object that a third-party reference work assigns — never
    # the holding source's claim nor the library's (the Gregory–Aland
    # reference table's manuscript dates: config/gregory_aland_dates.yml,
    # date_raw naming the list); "edition" is a
    # print/edition year that must never masquerade as the text's dating
    # (P109-4); "silver" is a model/tool ESTIMATE projected from the
    # local-dates shelf (Store::SilverDates — never an upstream claim, and
    # never the primary date while any upstream date exists). The set is
    # CLOSED: a class reaches the timeline only through an extractor or
    # projection that mints it, so a new class is a deliberate addition
    # here, never a string that silently matches nothing.
    #
    # `search --date-basis` filters on the class of a document's PRIMARY
    # dated row — the one `nabu show` renders and `export documents
    # --with-axes` ships: document grain, at least one bound, ranked by
    # class (RANK: composition, then lifetime, then artifact, then attributed, then
    # edition, then the silver estimate — a work's composition date is its date wherever one
    # exists, and a print year or an estimate never outranks an upstream
    # date of the text; the cited work-date lane, WORK_AXIS_SOURCE, leads
    # the composition class), then the earliest by coalesce(not_before,
    # not_after), then row id. The holdout discipline for dating research
    # as a flag, not a join: `--date-basis silver` is exactly the documents
    # only an estimate dates.
    module DateBasis
      ARTIFACT = "artifact"
      ATTRIBUTED = "attributed"
      COMPOSITION = "composition"
      EDITION = "edition"
      SILVER = "silver" # Store::SilverDates::DATE_CLASS (pinned by test)
      SILVER_AXIS_SOURCE = "silver-dates" # Store::SilverDates::AXIS_SOURCE (pinned by test)

      # The cited work-date lane (Store::TimelineBuilder::WorkDates::
      # AXIS_SOURCE, pinned by test): a work's OWN composition date (the year
      # a speech was delivered, a play produced) — class composition, ranked
      # ahead of every other composition row, because the concordance lanes'
      # composition rows date the AUTHOR (a life span, a century), and the
      # earliest-first tie-break would otherwise let a birth year win.
      WORK_AXIS_SOURCE = "work-dates"
      # const: an ordering key, not a corpus claim.
      WORK_RANK = -1

      # An author's LIFETIME (birth to death, as a reference or the source
      # states it): it bounds every work the author wrote, but it is not the
      # work's date, so it is never labelled composition. Ranked after the
      # composition class (a work's own year or era) and before an
      # artifact's date; read by the date window like every upstream class.
      LIFETIME = "lifetime"

      KNOWN = [ARTIFACT, ATTRIBUTED, COMPOSITION, EDITION, LIFETIME, SILVER].freeze

      # The primary-row rank per class (lower wins). Silver is ranked by
      # its LANE (Store::SilverDates::AXIS_SOURCE), as before the class
      # rank existed, so an estimate can never outrank an upstream row
      # whatever class it carries.
      RANK = { COMPOSITION => 0, LIFETIME => 1, ARTIFACT => 2, ATTRIBUTED => 3, EDITION => 4, SILVER => 5 }.freeze

      # const: what a reader is shown for a class where the stored word
      # alone misleads; the other classes read as stored.
      LABELS = { LIFETIME => "author's lifetime", EDITION => "edition's print year" }.freeze

      module_function

      # The words a reader is shown for +klass+ (a NULL class is artifact).
      def label(klass)
        klass ||= ARTIFACT
        LABELS.fetch(klass, klass)
      end

      # The rank of one axis row Hash (:axis_source, :date_class); a NULL
      # class (a pre-058 catalog) ranks as artifact.
      def rank(row)
        return RANK.fetch(SILVER) if row[:axis_source] == SILVER_AXIS_SOURCE
        return WORK_RANK if row[:axis_source] == WORK_AXIS_SOURCE

        RANK.fetch(row[:date_class] || ARTIFACT, RANK.fetch(ARTIFACT))
      end

      # The same rank as a SQL expression over an axes table alias.
      def rank_expr(axes = Sequel[:document_axes])
        klass = Sequel.function(:coalesce, axes[:date_class], ARTIFACT)
        Sequel.case([[{ axes[:axis_source] => SILVER_AXIS_SOURCE }, RANK.fetch(SILVER)],
                     [{ axes[:axis_source] => WORK_AXIS_SOURCE }, WORK_RANK],
                     [{ klass => COMPOSITION }, RANK.fetch(COMPOSITION)],
                     [{ klass => LIFETIME }, RANK.fetch(LIFETIME)],
                     [{ klass => ATTRIBUTED }, RANK.fetch(ATTRIBUTED)],
                     [{ klass => EDITION }, RANK.fetch(EDITION)]], RANK.fetch(ARTIFACT))
      end

      # A --date-basis value (a comma list String, or an Array of names) →
      # the sorted, de-duplicated class list; nil when absent. An unknown
      # name is refused naming the known set (never a silent empty page);
      # an empty list is refused too — "no basis" is the absence of the
      # flag.
      def parse(value)
        return nil if value.nil?

        names = Array(value).flat_map { |item| item.to_s.split(",") }
                            .map { |name| name.strip.downcase }
                            .reject(&:empty?).uniq
        raise Nabu::Error, "date basis: give at least one class (#{KNOWN.join(', ')})" if names.empty?

        unknown = names - KNOWN
        unless unknown.empty?
          raise Nabu::Error, "unknown date basis #{unknown.map(&:inspect).join(', ')} " \
                             "(choose from #{KNOWN.join(', ')})"
        end
        names.sort
      end

      # { document_id => its PRIMARY dated row } for +document_ids+ — document
      # grain, at least one bound, the least (rank, coalesce(not_before,
      # not_after), id): this module's rule, read off the document_id index
      # (one read, never a scan). Rows carry :document_id, :id, :not_before,
      # :not_after, :date_class, :axis_source. {} on a catalog without the
      # timeline.
      def primary_rows(catalog, document_ids)
        return {} if document_ids.empty? || !catalog.table_exists?(:document_axes)

        catalog[:document_axes].where(document_id: document_ids, passage_seq_from: nil)
                               .where(Sequel.|(Sequel.~(not_before: nil), Sequel.~(not_after: nil)))
                               .select(:document_id, :id, :not_before, :not_after, :date_class, :axis_source)
                               .all.group_by { |row| row[:document_id] }
                                   .transform_values do |rows|
                                     rows.min_by { |row| [rank(row), row[:not_before] || row[:not_after], row[:id]] }
                                   end
      end

      # The century a line of a document is shown in — #century, unless the
      # placement rule counts the document in no century (it is one of
      # +unplaced+, the ids Store::CenturyPlacement.unplaced_ids gives, or
      # the row is too wide): then Store::CenturyPlacement::UNPLACED, so a
      # line never puts in a century a document the count by century
      # places in none. nil when neither bound is held.
      def placed_century(not_before, not_after, document_id:, unplaced:)
        return nil if not_before.nil? && not_after.nil?
        if unplaced.include?(document_id) || Store::CenturyPlacement.too_wide?(not_before, not_after)
          return Store::CenturyPlacement::UNPLACED
        end

        century(not_before, not_after)
      end

      # The label of a #placed_century (nil stays nil: undated).
      def placed_label(index) = index && Store::CenturyPlacement.label(index)

      # The signed century index (Nabu::Timeline's: 1st c. CE = 1, 1st c.
      # BCE = -1) of the midpoint of one row's bounds, taken on the
      # astronomical year line as the lemma card's rollup takes its
      # envelope's (Store::LemmaRollup.document_dates); one bound alone is
      # its own midpoint. nil when neither bound is held.
      def century(not_before, not_after)
        low = not_before || not_after
        high = not_after || not_before
        return nil if low.nil?

        astronomical = ->(year) { year.negative? ? year + 1 : year }
        mid = (astronomical.call(low) + astronomical.call(high)) / 2
        mid.positive? ? (mid + 99) / 100 : -((100 - mid) / 100)
      end
    end
  end
end
