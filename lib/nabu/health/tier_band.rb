# frozen_string_literal: true

require_relative "trend_rules"

module Nabu
  module Health
    # The tier invariant (architecture §5, "Index tiers"): each corpus
    # source's declared tier read against the language curve
    # (`language_curve`, the precompiled per-source × century passage
    # counts Store::LemmaRollup writes), so a declaration the measurement
    # no longer supports is seen at the next `nabu health`:
    #
    # - a PRINT source with under 90% of its dated passages from 1500 on;
    # - a CORE source at or over that line whose tier reason names no
    #   exemption (its ground is a measurement — "date line", "undated" —
    #   not one of SourceRegistry::TIER_EXEMPT_GROUNDS);
    # - a core source whose reason says "modern" while under 40% of its
    #   dated passages are from 1800 on.
    #
    # Undated passages are outside every share (they cannot be tested);
    # a source with none dated, or rows undeclared (the default core of a
    # dictionary or a test registry), is silent. One aggregate read over a
    # table of a few thousand rows — milliseconds.
    class TierBand
      # const: the rule's date-band line — at least 90% of dated passages
      PRINT_LINE = 0.90

      # const: the century the print line starts at (1500 CE, signed century 16)
      PRINT_CENTURY = 16

      # const: the century "modern" starts at (1800 CE, signed century 19)
      MODERN_CENTURY = 19

      # const: the floor a "modern" reason needs from 1800 on; the ruled
      # print-after-1800 sources run from 48.6% (dta) upward
      MODERN_FLOOR = 0.40

      def initialize(registry:, catalog:)
        @registry = registry
        @catalog = catalog
      end

      def findings
        shares = measured_shares
        return [] if shares.empty?

        @registry.each_source.filter_map do |entry|
          next if entry.tier_reason.nil?

          measured = shares[entry.slug] or next
          judge(entry, *measured)
        end
      end

      private

      def judge(entry, late, modern)
        if entry.print_tier?
          return nil if late >= PRINT_LINE

          finding("#{entry.slug} is declared #{label('print')} but only #{pct(late)} of its dated passages " \
                  "are from 1500 on — under the 90% line; declare it core or record the ruling in its tier_reason")
        elsif late >= PRINT_LINE && !SourceRegistry::TIER_EXEMPT_GROUNDS.include?(entry.tier_ground)
          finding("#{entry.slug}: #{pct(late)} of its dated passages are from 1500 on — over the 90% line — " \
                  "and its tier_reason names no exemption; declare it print or name the exemption")
        elsif entry.tier_ground == "modern" && modern < MODERN_FLOOR
          finding("#{entry.slug}: its tier_reason says modern, but only #{pct(modern)} of its dated passages " \
                  "are from 1800 on; name the ground that holds")
        end
      end

      # { slug => [share from 1500 on, share from 1800 on] } over dated rows.
      def measured_shares
        return {} unless @catalog&.table_exists?(:language_curve) && @catalog.table_exists?(:sources)

        century = Sequel[:language_curve][:century]
        passages = Sequel[:language_curve][:passages]
        @catalog[:language_curve]
          .join(:sources, id: :source_id)
          .exclude(century => nil)
          .group(Sequel[:sources][:slug])
          .select(Sequel[:sources][:slug].as(:slug),
                  Sequel.function(:sum, passages).as(:dated),
                  Sequel.function(:sum, Sequel.case({ (century >= PRINT_CENTURY) => passages }, 0)).as(:late),
                  Sequel.function(:sum, Sequel.case({ (century >= MODERN_CENTURY) => passages }, 0)).as(:modern))
          .all
          .select { |row| row[:dated].to_i.positive? }
          .to_h { |row| [row[:slug], [row[:late].to_f / row[:dated], row[:modern].to_f / row[:dated]]] }
      end

      def label(tier) = "#{tier} (#{SourceRegistry::TIER_LABELS.fetch(tier)})"

      def pct(share) = format("%.1f%%", share * 100)

      def finding(message)
        Finding.new(kind: :tier_band, severity: :soft, message: message)
      end
    end
  end
end
