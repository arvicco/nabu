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

      # One resolved tier: its name and the catalog-side filters it adds.
      Scope = Data.define(:tier, :filters) do
        # What a reader is told was searched.
        def label = TierScope::LABELS.fetch(tier)

        # The other tier's scope, for the one bounded probe a short page
        # makes; nil under `all` (nothing outside it).
        def other(print_slugs)
          case tier
          when "core" then TierScope.build("print", print_slugs)
          when "print" then TierScope.build("core", print_slugs)
          end
        end
      end

      module_function

      # The scope for +tier+ (nil = the default), or the named source's own
      # tier when +source+ is given (+source_tier+: that source's declared
      # tier). An unknown tier raises Nabu::Error naming the set.
      def resolve(tier:, print_slugs:, source: nil, source_tier: nil)
        return Scope.new(tier: source_tier || DEFAULT, filters: {}) if source

        tier = (tier || DEFAULT).to_s
        raise Nabu::Error, "tier must be one of #{TIERS.join(', ')}, got #{tier.inspect}" unless TIERS.include?(tier)

        build(tier, print_slugs)
      end

      def build(tier, print_slugs)
        filters = case tier
                  when "core" then print_slugs.empty? ? {} : { exclude_sources: print_slugs }
                  when "print" then { only_sources: print_slugs }
                  else {}
                  end
        Scope.new(tier: tier, filters: filters)
      end
    end
  end
end
