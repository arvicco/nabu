# frozen_string_literal: true

# Nabu::MCP::Tools — the index tier on every lane of nabu_search and on
# nabu_concord (architecture §5, "Index tiers"). A partial of
# lib/nabu/mcp/tools.rb, the registry that loads it after the search tool.
module Nabu
  module MCP
    class Tools
      # The tier +args+ asks a lane to read (Query::TierScope), or nil when
      # the library has no print tier. +bounded+: the lanes that read the
      # full-text index's rowid space take the tier table's ranges
      # (TierScope.bounded); plain text search keeps its catalogue filter.
      #
      # The scope carries the reader's text-quality restriction
      # (`quality` / `min_quality`, #quality_restriction); a library with
      # no print tier and no restriction asked reads with no scope at all.
      def lane_tier_scope(args, source, catalog, bounded: true)
        registry = resolve(@registry)
        print_slugs = registry.respond_to?(:tier_slugs) ? registry.tier_slugs("print") : []
        quality = quality_restriction(args)
        return nil if print_slugs.empty? && quality.empty?
        return Query::TierScope.build("all", []).with(quality: quality) if print_slugs.empty?

        scope = Query::TierScope.resolve(tier: args["tier"], print_slugs: print_slugs, source: source,
                                         source_tier: source && registry[source]&.tier, quality: quality)
        bounded ? Query::TierScope.bounded(scope, Store::TierRuns.snapshot(catalog), print_slugs) : scope
      end

      # +scope+ carrying the licence classes this surface leaves out unless
      # asked (EXCLUDED_LICENSE_CLASSES), beside the text-quality
      # restriction: every catalogue read of a lane that honours the
      # scope leaves them out as it reads, so a page whose best hits are
      # restricted fills with the hits behind them. +scope+ unchanged
      # under include_restricted; a library with no scope reads with one
      # over the whole library. A count keeps its own scope: it takes the
      # classes off itself.
      def held_out_scope(scope, include_restricted)
        return scope if include_restricted

        scope ||= Query::TierScope.build("all", [])
        scope.with(quality: scope.quality_filters.merge(exclude_licenses: EXCLUDED_LICENSE_CLASSES))
      end

      # The licence classes a scoped lane's run leaves out
      # ({ exclude_licenses: classes }, {} under include_restricted).
      def held_out_licenses(include_restricted)
        include_restricted ? {} : { exclude_licenses: EXCLUDED_LICENSE_CLASSES }
      end

      # The catalogue filter for the reader's `quality` / `min_quality`
      # (Nabu::TextQuality.filter over the registry's labels); {} when
      # neither is given. An unknown value is an argument error.
      def quality_restriction(args)
        wanted = TextQuality.wanted(quality: string_arg(args, "quality"), min: string_arg(args, "min_quality"))
        return {} if wanted.nil?

        TextQuality.filter(wanted, source_text_qualities)
      rescue Nabu::Error => e
        raise InvalidArguments, e.message
      end

      # { source slug => text-quality label } from the registry; {} when
      # the server holds none.
      def source_text_qualities
        registry = resolve(@registry)
        registry.respond_to?(:text_qualities) ? registry.text_qualities : {}
      end

      # A record's text-quality field ({ text_quality: label }, every
      # label including edited — nabu_show states it as a card does);
      # {} when the source has none.
      def quality_field(slug)
        quality = source_text_qualities[slug.to_s]
        quality ? { text_quality: quality } : {}
      end

      # Does the library hold a print tier (the tier record's subject)?
      def print_tier?
        registry = resolve(@registry)
        registry.respond_to?(:tier_slugs) && registry.tier_slugs("print").any?
      end

      # The other tier's scope, bounded like +scope+ (for a lane's probe).
      def other_tier_scope(scope, catalog)
        print_slugs = resolve(@registry).tier_slugs("print")
        other = scope.other(print_slugs) or return nil
        return other unless scope.ranges || scope.unbounded

        Query::TierScope.bounded(other, Store::TierRuns.snapshot(catalog), print_slugs)
      end

      # A count over the whole library in its two parts: under tier all,
      # with a usable tier table, { "core" => n, "print" => m }, each part
      # counted by the block under its own bounded tier; nil otherwise.
      def tier_parts(scope, catalog)
        return nil unless scope&.tier == "all"

        print_slugs = resolve(@registry).tier_slugs("print")
        snapshot = Store::TierRuns.snapshot(catalog)
        return nil unless snapshot.usable?

        %w[core print].to_h do |tier|
          part = Query::TierScope.build(tier, print_slugs).with(quality: scope.quality)
          [tier, yield(Query::TierScope.bounded(part, snapshot, print_slugs))]
        end
      end

      # The sources a scoped lane reads under +scope+
      # (TierScope.scoped_sources): nil = as it always read, [] = none of
      # its sources is in the tier.
      def tier_lane_sources(scope, lane_slugs, sources)
        return sources unless scope

        Query::TierScope.scoped_sources(scope, resolve(@registry).tier_slugs("print"), lane_slugs, sources)
      end

      # The scoped lane's read as its run keywords ({ sources:,
      # exclude_sources: }, TierScope.scoped_read): a core read of a lane
      # holding print sources leaves those out rather than naming every
      # core source.
      def tier_lane_read(scope, lane_slugs, sources)
        return { sources: sources, exclude_sources: [] } unless scope

        Query::TierScope.scoped_read(scope, resolve(@registry).tier_slugs("print"), lane_slugs, sources)
      end

      # The tier facts a lane's payload carries (render_search's +tier+):
      # the tier read, the searched clause, the unbounded note, and — on a
      # short page with no named source — the pointer when +probe+ (called
      # with the other tier's scope) finds a match there.
      def lane_tier_record(scope, catalog, short:, source:, note: nil, &probe)
        return nil unless scope && print_tier?

        pointer = nil
        if short && source.nil? && probe && (other = other_tier_scope(scope, catalog)) && probe.call(other)
          pointer = "the #{other.tier} tier also has matches (#{other.label}) — set tier to #{other.tier} or all"
        end
        { tier: scope.tier, label: scope.label, searched: ["searched #{scope.label}", note].compact.join(" — "),
          pointer: pointer }
      end

      # +payload+ (a lane's hash) with the tier record folded in: `tier`
      # and the clauses appended to its note.
      def with_tier(payload, record)
        return payload unless record

        clauses = [record[:searched], record[:pointer]].compact.join(" — ")
        payload.merge(tier: record[:tier], note: [payload[:note], clauses].compact.join(" — "))
      end
    end
  end
end
