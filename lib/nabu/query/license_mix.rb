# frozen_string_literal: true

require_relative "language_aliases"
require_relative "../store/source_stats"

module Nabu
  module Query
    # Where one effective licence class lives, source by source, read off
    # the source_stats derived table (Store::SourceStats — the counts the
    # status census composes, maintained at write time) and never off the
    # documents: the full-text and lemma indexes carry no licence, and a
    # document's licence is its override over its source's class, so a
    # count under a licence has to know which sources the class covers.
    #
    # Per source, the live passages whose effective class is +klass+ are
    # the source-class passages (all of them minus every overridden one)
    # when the source's class is +klass+, plus the passages of documents
    # overridden to +klass+. Against the source's live passages that makes
    # the source PURE (every passage is of the class: the licence filter
    # is a no-op on it), MIXED (some are), or ZERO (none are: the filter
    # drops it whole). Under +lang+ the same split is read for the
    # passages in that language only (the per-language stats rows and the
    # per-language override triples), so a source whose other-class
    # passages are all in other languages is pure for the language asked.
    #
    # Cost: the two small stats tables (a row per source, a row per source
    # and language), a few milliseconds whatever the library's size.
    class LicenseMix
      # The sources holding passages, split three ways (slugs), and the
      # passages of the class and in all over them.
      Split = Data.define(:pure, :mixed, :zero, :class_passages, :passages)

      def initialize(catalog:)
        @catalog = catalog
      end

      # The Split for +klass+, over +sources+ (slugs; nil = every source)
      # and +lang+ (a passage language; nil = every one) — or nil when the
      # stats do not carry the passage grain of the overrides (a catalog
      # predating it, or a source whose row was never derived), which the
      # caller reads as "not known".
      def split(klass, lang: nil, sources: nil)
        overrides = Store::SourceStats.override_passages(@catalog) or return nil

        codes = (LanguageAliases.variants(lang) if lang)
        totals = passages(codes)
        counted = @catalog[Store::SourceStats::TABLE].select_map(:source_id).to_set
        lists = { pure: [], mixed: [], zero: [] }
        sums = [0, 0]
        slugs_and_classes(sources).each do |id, slug, base|
          return nil if !counted.include?(id) && holds_documents?(id) # not derived yet: not known

          total = totals.fetch(id, 0)
          next if total.zero?

          moved = overrides.fetch(id, {}) or return nil # a row not derived yet: not known
          share = class_passages(klass, base, total, moved, codes)
          lists[bucket(share, total)] << slug
          sums = [sums[0] + share, sums[1] + total]
        end
        Split.new(**lists, class_passages: sums[0], passages: sums[1])
      end

      private

      def bucket(share, total)
        return :zero if share.zero?

        share == total ? :pure : :mixed
      end

      # {source_id => live passages} (in +codes+ when given).
      def passages(codes)
        if codes
          @catalog[Store::SourceStats::LANG_TABLE].where(language: codes).group(:source_id)
                                                  .select(:source_id, Sequel.function(:sum, :passages).as(:n))
                                                  .to_hash(:source_id, :n)
        else
          @catalog[Store::SourceStats::TABLE].select_hash(:source_id, :live_passages)
        end
      end

      # A source with no stats row holds nothing, unless its stats were
      # never derived (one probe of the documents' source index).
      def holds_documents?(source_id)
        !@catalog[:documents].where(source_id: source_id).empty?
      end

      def slugs_and_classes(sources)
        dataset = @catalog[:sources]
        dataset = dataset.where(slug: sources) if sources
        dataset.select_map(%i[id slug license_class])
      end

      # The source's live passages of effective class +klass+ (class note).
      def class_passages(klass, base, total, moved, codes)
        by_class = moved.transform_values do |by_language|
          by_language.sum { |language, count| codes.nil? || codes.include?(language) ? count : 0 }
        end
        overridden = by_class.values.sum
        (base == klass ? total - overridden : 0) + by_class.fetch(klass, 0)
      end
    end
  end
end
