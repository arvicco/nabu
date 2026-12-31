# frozen_string_literal: true

require "yaml"
require_relative "../timeline"
require_relative "../errors"

module Nabu
  module Store
    # Which century a dated document is counted in by `vocab --by-century`
    # and the per-century views built on it (Query::Century, the
    # precompiled Store::CenturyWords and Store::CenturyTermWords) — and
    # which dated documents are counted in none.
    #
    # == The rule
    #
    # A document-grain date row is counted in the century of its earliest
    # year (an open start falls back to the end). Two rows in one century
    # count once; rows in two centuries count in both.
    #
    # A row whose range covers more than WIDEST centuries is counted in no
    # century: "1st–6th c. CE" says the dater could not place the text
    # within a pair of neighbouring centuries, and counting it in the first
    # put every such text up to five centuries early (a mummy label dated
    # 1–600 counted among first-century documents). A document whose rows
    # are all that wide is "not placed in a century".
    #
    # A document is also not placed when its dates belong to someone or
    # something other than its text:
    #
    # - the works the TLG canon itself titles as fragments or testimonia
    #   ("Fragmenta", "Fragmentum", "Testimonia" …) or marks as spurious
    #   or doubtful ("[Sp.]", "[Sp.?]", "[Dub.]", or filed among the
    #   spuria and dubia). Their only date is the author's era, but the
    #   edition's text is the quoting authors' as much as the author's
    #   (Aeschylus' fragments quote Athenagoras; Herodian's "Partitiones"
    #   is a Byzantine compilation under his name). The canon's labels are
    #   read off the CLLG catalogue (cllg-freed's "work_title",
    #   "description" and "dubia"), and every edition of the same TLG work
    #   — Perseus, First1KGreek, GLAUx, Diorisis — follows them.
    # - the documents config/century_placement.yml names, each with the
    #   reason and the source it rests on (a stone whose date is that of an
    #   erased earlier text, not of the text cut over it).
    #
    # Nothing is redated and no word is lost: a document not placed still
    # counts in the totals and in a row of its own, and every search finds
    # it as before. Only the century it is counted in changes.
    module CenturyPlacement
      class ConfigError < Nabu::Error; end

      # const: the widest range, in centuries, counted in its earliest century — a ruled reading, stated in the docs
      WIDEST = 2
      # The key of the "not placed" row in the per-century tables (no century has index 0).
      UNPLACED = 0
      LABEL = "not placed in a century"

      # The CLLG catalogue: the TLG canon's titles, dates and markers.
      CANON_SOURCE = "cllg-freed"
      FRAGMENT_TITLES = %w[Fragment% Testimoni%].freeze
      DOUBT_MARKS = ["%[Sp.]%", "%[Sp.?]%", "%[Dub.]%"].freeze

      CTS_GREEK = "urn:cts:greekLit:"
      GLAUX = "urn:nabu:glaux:"
      DIORISIS = "urn:nabu:diorisis:"
      WORK_KEYS = [
        [CTS_GREEK, /\Aurn:cts:greekLit:(tlg\d{4}\.tlg\d{3})\./],
        [GLAUX, /\Aurn:nabu:glaux:(\d{4})-(\d{3})[a-z]?\z/],
        [DIORISIS, /\Aurn:nabu:diorisis:(\d{4}):(\d{3})\z/]
      ].freeze

      DEFAULT_PATH = File.expand_path("../../../config/century_placement.yml", __dir__)

      module_function

      # How many centuries a range covers (no century 0 between 1st c. BCE
      # and 1st c. CE); nil without both bounds or with a year 0.
      def centuries(not_before, not_after)
        return nil if not_before.nil? || not_after.nil? || not_before.zero? || not_after.zero?

        first = Nabu::Timeline.century_index(not_before)
        last = Nabu::Timeline.century_index(not_after)
        last - first + 1 - (first.negative? && last.positive? ? 1 : 0)
      end

      # A range wider than WIDEST centuries.
      def too_wide?(not_before, not_after)
        spanned = centuries(not_before, not_after)
        !spanned.nil? && spanned > WIDEST
      end

      # #too_wide? in SQL over +axes+ (a document_axes alias).
      def too_wide_expr(axes = Sequel[:document_axes])
        nb = axes[:not_before]
        na = axes[:not_after]
        first = century_sql(nb)
        last = century_sql(na)
        crossing = Sequel.case([[Sequel.&(Sequel.expr(nb) < Sequel.expr(0), Sequel.expr(na) > Sequel.expr(0)), 1]], 0)
        Sequel.&(Sequel.~(nb => nil), Sequel.~(na => nil), Sequel.~(nb => 0), Sequel.~(na => 0),
                 Sequel.expr(last - first + 1 - crossing) > WIDEST)
      end

      # #too_wide_expr in a form the (not_before, not_after) index of
      # document_axes can answer: for each century a held not_before falls
      # in (the span read off the index's own MIN and MAX), the rows that
      # start in it and end past the century after it — one index range
      # per century, so asking whether any row is too wide reads the
      # index, never the table. ANDed with #too_wide_expr, so the rows are
      # exactly the ones it names. nil when no row has a start year.
      # +table+: the document_axes dataset the span is read from.
      def too_wide_search(table, axes = Sequel[:document_axes])
        low = table.min(:not_before)
        high = table.max(:not_before)
        return nil if low.nil?

        first = Nabu::Timeline.century_index(low.zero? ? 1 : low)
        last = Nabu::Timeline.century_index(high.zero? ? -1 : high)
        ranges = (first..last).reject(&:zero?).map do |index|
          from, to = Nabu::Timeline.century_bounds(index)
          beyond = Nabu::Timeline.century_bounds(index == -1 ? 1 : index + 1).last
          Sequel.&(Sequel.expr(axes[:not_before]) >= from, Sequel.expr(axes[:not_before]) <= to,
                   Sequel.expr(axes[:not_after]) > beyond)
        end
        return nil if ranges.empty?

        Sequel.&(Sequel.|(*ranges), too_wide_expr(axes))
      end

      # The signed century index of a year, in SQL (Store::CenturyWords.century_expr).
      def century_sql(year)
        magnitude = ((Sequel.function(:abs, year) - 1) / 100) + 1
        Sequel.case([[Sequel.expr(year) > Sequel.expr(0), magnitude]], Sequel.expr(0) - magnitude)
      end

      # The century key of a date row in SQL: UNPLACED for a row too wide
      # or a document in +unplaced+ (ids), else the century of +year+.
      def century_key(axes, year, unplaced)
        Sequel.case([[Sequel.|(too_wide_expr(axes), unplaced_condition(axes, unplaced)), UNPLACED]],
                    century_sql(year))
      end

      def unplaced_condition(axes, unplaced)
        return Sequel.lit("0") if unplaced.empty?

        Sequel.expr(axes[:document_id] => unplaced.to_a)
      end

      # The ids of the documents counted in no century whatever their
      # dates (the class note): the works dated only by their author, and
      # the documents the table names.
      def unplaced_ids(catalog, table: Overrides.default)
        author_dated_ids(catalog) | override_ids(catalog, table)
      end

      # The TLG work keys ("tlg0085.tlg008") the canon titles as fragments
      # or testimonia or marks as spurious or doubtful.
      def author_dated_works(catalog)
        source = catalog[:sources].where(slug: CANON_SOURCE).get(:id) or return Set.new
        json = ->(path) { Sequel.function(:json_extract, Sequel[:documents][:metadata_json], path) }
        title = json.call("$.work_title")
        description = json.call("$.description")
        marked = FRAGMENT_TITLES.map { |pattern| Sequel.like(title, pattern) } +
                 DOUBT_MARKS.map { |pattern| Sequel.like(description, pattern) } +
                 [Sequel.expr(json.call("$.dubia") => 1)]
        catalog[:documents].where(source_id: source).where(Sequel.|(*marked))
                           .select_map(json.call("$.tlg")).compact.to_set
      end

      # Every document of a work #author_dated_works names, in any edition
      # keyed by its TLG numbers.
      def author_dated_ids(catalog)
        works = author_dated_works(catalog)
        return Set.new if works.empty?

        WORK_KEYS.each_with_object(Set.new) do |(prefix, pattern), ids|
          catalog[:documents].where(Sequel.expr(:urn) >= prefix)
                             .where(Sequel.expr(:urn) < prefix.sub(/:\z/, ";"))
                             .select_map(%i[id urn]).each do |id, urn|
            match = pattern.match(urn) or next
            key = match[2] ? "tlg#{match[1]}.tlg#{match[2]}" : match[1]
            ids << id if works.include?(key)
          end
        end
      end

      def override_ids(catalog, table)
        return Set.new if table.nil? || table.urns.empty?

        catalog[:documents].where(urn: table.urns).select_map(:id).to_set
      end

      # The row label of a century key.
      def label(index) = index == UNPLACED ? LABEL : Nabu::Timeline.century_label(index)

      # The documents config/century_placement.yml names: urn → reason
      # and source. Validated at load: every row carries both.
      class Overrides
        Row = Data.define(:urn, :reason, :source)

        def self.load(path)
          return nil unless File.file?(path)

          new(YAML.safe_load_file(path) || {})
        end

        # The config-repo table, memoized per process.
        def self.default
          return @default if defined?(@default)

          @default = load(DEFAULT_PATH)
        end

        def self.reset!
          remove_instance_variable(:@default) if defined?(@default)
        end

        attr_reader :rows

        def initialize(doc)
          @rows = (doc["documents"] || {}).map do |urn, spec|
            spec ||= {}
            reason = spec["reason"].to_s.strip
            source = spec["source"].to_s.strip
            if reason.empty? || source.empty?
              raise ConfigError, "century_placement.yml: #{urn} needs a reason and a source"
            end

            Row.new(urn: urn.to_s, reason: reason, source: source)
          end.freeze
        end

        def urns = @rows.map(&:urn)
      end
    end
  end
end
