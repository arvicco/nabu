# frozen_string_literal: true

module Nabu
  module Query
    # The index tier a text search reads (architecture §5, "Index tiers").
    # Default search reads the CORE — everything outside the printed books
    # of 1500–1800; `print` reads those books alone; `all` reads both. A
    # named source reads its own tier: the source filter already narrows
    # the page, so no tier filter rides beside it.
    #
    # The filter is catalog-side (CatalogJoin's exclude_sources /
    # only_sources): the ranked window is fetched as always and each hit's
    # source looked up by key, the filtered walk filling a thinned page —
    # the over-fetch. Measured on the live index 2026-12-27 through
    # Query::Search#run, warm, page of 20: "arma virumque cano" 0.13–0.32 s,
    # "virumque" 0.06–0.09 s, "quidditas" 0.02–0.04 s, "love" 0.77–0.96 s,
    # "deus" 0.43–0.74 s. A negative `source :` MATCH conjunct over the same
    # sources cost 3.5–45 s and was set aside.
    #
    # Every other lane reads the tier by rowid ranges: .bounded joins the
    # tier table's runs (Store::TierRuns) into the tier's stretches, and
    # Scope#segments hands a lane those stretches (read unfiltered) and the
    # live tail past the build (read through the catalogue filter). The
    # scoped lanes, whose own index covers a listed set of sources, read
    # the tier as a source set instead (.scoped_sources).
    #
    # +print_slugs+ is the registry's print list
    # (SourceRegistry#tier_slugs("print")), handed in by the caller so the
    # query layer reads no registry of its own.
    module TierScope
      # const: the tiers a reader can name (SourceRegistry::TIERS plus both together)
      TIERS = %w[core print all].freeze
      DEFAULT = "core"

      LABELS = {
        "core" => "the core library (everything outside the printed books of 1500–1800)",
        "print" => "the printed books of 1500–1800",
        "all" => "the whole library (the core and the printed books of 1500–1800)"
      }.freeze

      # One resolved tier: its name, the catalog-side filters it adds, and —
      # for the lanes that read the full-text index's rowid space — its
      # +ranges+ (a Ranges, nil = not bounded: the tier `all`, or no usable
      # tier table) and +unbounded+ (why a core or print read could not be
      # bounded, nil when it was or did not need to be).
      #
      # +quality+ is the reader's text-quality restriction riding beside the
      # tier (Nabu::TextQuality.filter: { exclude_quality: [slugs] }, {}
      # when none): kept apart from +filters+ so it never makes a scope
      # "narrowing" nor drops inside a bounded stretch, and merged into
      # every catalogue read of the lanes that honour it (#quality_filters).
      Scope = Data.define(:tier, :filters, :ranges, :unbounded, :quality) do
        def initialize(ranges: nil, unbounded: nil, quality: {}, **) = super

        # The quality restriction as catalogue filters ({} when none).
        def quality_filters = quality || {}

        # What a reader is told was searched.
        def label = TierScope::LABELS.fetch(tier)

        # The other tier's scope, for the one bounded probe a short page
        # makes; nil under `all` (nothing outside it).
        def other(print_slugs)
          across = case tier
                   when "core" then TierScope.build("print", print_slugs)
                   when "print" then TierScope.build("core", print_slugs)
                   end
          across&.with(quality: quality)
        end

        # Does the scope narrow anything (a core or print read)?
        def narrowing? = !filters.empty?

        # The lanes' segments: [lo, hi, live] ascending — rowid ranges of
        # the tier (live false: every id in them is the tier's), then the
        # passages filed since the tier table was built (hi nil, live
        # true: read through the catalogue's tier filter). nil when the
        # scope is not bounded.
        def segments
          return nil unless ranges

          ranges.bounded.map { |lo, hi| [lo, hi, false] } + [[ranges.live_from, nil, true]]
        end

        # The line a lane reads out when the tier could not be bounded and
        # it read the whole library instead; nil otherwise.
        def unbounded_note
          return nil unless unbounded

          "#{unbounded}, so this read the whole library, not #{TierScope::LABELS.fetch(tier).sub(/ \(.*\)\z/, '')} " \
            "alone"
        end
      end

      # The rowid ranges of one tier (Store::TierRuns snapshot): +bounded+
      # the merged [lo, hi] stretches holding the tier's passages up to the
      # build's high-water mark, +live_from+ the first id past it.
      Ranges = Data.define(:bounded, :live_from)

      module_function

      # The scope for +tier+ (nil = the default), or the named source's own
      # tier when +source+ is given (+source_tier+: that source's declared
      # tier). An unknown tier raises Nabu::Error naming the set.
      # +quality+: the text-quality restriction the scope carries
      # (Scope#quality).
      def resolve(tier:, print_slugs:, source: nil, source_tier: nil, quality: {})
        return Scope.new(tier: source_tier || DEFAULT, filters: {}, quality: quality) if source

        tier = (tier || DEFAULT).to_s
        raise Nabu::Error, "tier must be one of #{TIERS.join(', ')}, got #{tier.inspect}" unless TIERS.include?(tier)

        build(tier, print_slugs).with(quality: quality)
      end

      def build(tier, print_slugs)
        filters = case tier
                  when "core" then print_slugs.empty? ? {} : { exclude_sources: print_slugs }
                  when "print" then { only_sources: print_slugs }
                  else {}
                  end
        Scope.new(tier: tier, filters: filters)
      end

      # The sources a SCOPED lane reads under +scope+ — a lane whose own
      # index covers a listed set of sources (+scope_slugs+: the
      # translations, annotations, gloss and fragment lanes), where the
      # tier is a source filter the lane's index already answers: the
      # lane's sources in the tier, intersected with +axis_slugs+ (an
      # --axis, nil when none). nil when the tier narrows nothing here
      # (every source of the lane is in it): the lane reads as it always
      # has. [] when none of the lane's sources is in the tier.
      def scoped_sources(scope, print_slugs, scope_slugs, axis_slugs)
        return axis_slugs unless scope.narrowing?

        print = print_slugs.to_set
        in_tier = scope_slugs.select { |slug| print.include?(slug) == (scope.tier == "print") }
        return axis_slugs if in_tier.size == scope_slugs.size

        axis_slugs ? axis_slugs & in_tier : in_tier
      end

      # The lane's print sources to leave out, for the core read of a scoped
      # lane whose index can say NOT (the annotations lane): the print
      # slugs among +scope_slugs+ when the scope is the core and no --axis
      # narrows it — the few sources to exclude rather than the many to
      # include; [] otherwise (the caller reads .scoped_sources).
      def scoped_exclusion(scope, print_slugs, scope_slugs, axis_slugs)
        return [] unless scope.tier == "core" && scope.narrowing? && axis_slugs.nil?

        scope_slugs & print_slugs
      end

      # The read a SCOPED lane makes under +scope+, as the lane's run
      # keywords: { sources:, exclude_sources: }. The guard every scoped
      # lane takes: a core read of a lane whose sources include print ones
      # leaves those few out (exclude_sources — `NOT source : (…)` inside
      # an index MATCH, a NOT IN on the catalogue side) instead of naming
      # every core source in an OR that grows with the lane (on the
      # annotations lane 0.18 s against 0.01 s, 2026-12-28). Otherwise
      # sources is .scoped_sources: nil = as the lane always read, [] = no
      # source of the lane is in the tier (read nothing).
      def scoped_read(scope, print_slugs, scope_slugs, axis_slugs)
        sources = scoped_sources(scope, print_slugs, scope_slugs, axis_slugs)
        excluded = sources == [] ? [] : scoped_exclusion(scope, print_slugs, scope_slugs, axis_slugs)
        return { sources: axis_slugs, exclude_sources: excluded } unless excluded.empty?

        { sources: sources, exclude_sources: [] }
      end

      # +scope+ with its rowid ranges taken from +snapshot+ (a
      # Store::TierRuns::Snapshot) for the lanes that bound index reads —
      # or, when the snapshot is not usable, marked unbounded with its
      # reason. A scope that narrows nothing (all, or a library with no
      # print tier, or a named source) is returned as it is.
      def bounded(scope, snapshot, print_slugs)
        return scope unless scope.narrowing?
        return scope.with(unbounded: snapshot.reason) unless snapshot.usable?

        print = print_slugs.to_set
        want = scope.tier == "print"
        stretches = []
        snapshot.runs.each do |lo, hi, slug|
          if print.include?(slug) == want
            last = stretches.last
            if last && last[2] == :open
              last[1] = hi
            else
              stretches << [lo, hi, :open]
            end
          elsif stretches.last
            stretches.last[2] = :closed
          end
        end
        scope.with(ranges: Ranges.new(bounded: stretches.map { |lo, hi, _| [lo, hi] },
                                      live_from: snapshot.high_water + 1))
      end
    end
  end
end
