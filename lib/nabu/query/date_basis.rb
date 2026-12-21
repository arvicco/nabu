# frozen_string_literal: true

require_relative "../errors"

module Nabu
  module Query
    # The date-basis vocabulary (P122-1): what a timeline row's envelope is
    # a date OF, as document_axes.date_class stores it (migration 034;
    # required on every row since migration 058). "artifact" — what every
    # row an extractor mints without a class stores — is the source's own
    # artifact/typed date (a findspot dating, a manuscript origDate; a
    # catalog that predates 058 still holds NULL for it, and every reader
    # coalesces); "composition" is attributed author-era dating
    # (the aggressive-mining law's own labeled class); "attributed" is a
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
    # class (RANK: composition, then artifact, then attributed, then
    # edition, then the silver estimate — a work's composition date is its date wherever one
    # exists, and a print year or an estimate never outranks an upstream
    # date of the text), then the earliest by coalesce(not_before,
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

      KNOWN = [ARTIFACT, ATTRIBUTED, COMPOSITION, EDITION, SILVER].freeze

      # The primary-row rank per class (lower wins). Silver is ranked by
      # its LANE (Store::SilverDates::AXIS_SOURCE), as before the class
      # rank existed, so an estimate can never outrank an upstream row
      # whatever class it carries.
      RANK = { COMPOSITION => 0, ARTIFACT => 1, ATTRIBUTED => 2, EDITION => 3, SILVER => 4 }.freeze

      module_function

      # The rank of one axis row Hash (:axis_source, :date_class); a NULL
      # class (a pre-058 catalog) ranks as artifact.
      def rank(row)
        return RANK.fetch(SILVER) if row[:axis_source] == SILVER_AXIS_SOURCE

        RANK.fetch(row[:date_class] || ARTIFACT, RANK.fetch(ARTIFACT))
      end

      # The same rank as a SQL expression over an axes table alias.
      def rank_expr(axes = Sequel[:document_axes])
        klass = Sequel.function(:coalesce, axes[:date_class], ARTIFACT)
        Sequel.case([[{ axes[:axis_source] => SILVER_AXIS_SOURCE }, RANK.fetch(SILVER)],
                     [{ klass => COMPOSITION }, RANK.fetch(COMPOSITION)],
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
    end
  end
end
