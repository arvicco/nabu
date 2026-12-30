# frozen_string_literal: true

# Nabu::CLI — the index tier on every search lane (architecture §5,
# "Index tiers"). A partial of lib/nabu/cli/query.rb, which loads it.
module Nabu
  class CLI < Thor
    no_commands do
      # The tier a lane reads (Query::TierScope): --tier, the named
      # source's own tier, or the core — bounded by the tier table
      # (Store::TierRuns) for the lanes that read the full-text index's
      # rowid space.
      def lane_tier_scope(catalog, registry)
        scope = search_tier_scope(registry)
        print = registry.tier_slugs("print")
        return scope if print.empty?

        Nabu::Query::TierScope.bounded(scope, Nabu::Store::TierRuns.snapshot(catalog), print)
      end

      # The tier lines of a lane's footer: what was searched (only while
      # the library has a print tier), the note when the tier could not be
      # bounded, and — on a short page — the pointer (#say_tier_pointer).
      def say_lane_tier(scope, registry, note: nil, short: false, &probe)
        return if registry.tier_slugs("print").empty?

        say "searched #{scope.label}"
        say "note: #{note}" if note
        say_tier_pointer(scope, registry, &probe) if short && probe
      end

      # One line when +probe+ (called once with the other tier's scope)
      # finds a match there — the short page's single bounded look across.
      # Silent under --source (its own tier) and under all.
      def say_tier_pointer(scope, registry, &probe)
        print = registry.tier_slugs("print")
        return if print.empty? || options[:source]

        across = scope.other(print) or return
        return unless probe.call(across)

        say "the #{across.tier} tier also has matches (#{across.label}) — add --tier #{across.tier} or --tier all"
      end

      # A count over the whole library told in its two parts: under --tier
      # all, with a usable tier table, { "core" => n, "print" => m } — each
      # part counted by the block under its own bounded tier, the total
      # their sum; nil otherwise (one count over everything).
      def tier_count_parts(scope, catalog, registry)
        print = registry.tier_slugs("print")
        return nil unless scope.tier == "all" && !print.empty? && !options[:source]

        snapshot = Nabu::Store::TierRuns.snapshot(catalog)
        return nil unless snapshot.usable?

        %w[core print].to_h do |tier|
          part = Nabu::Query::TierScope.build(tier, print).with(quality: scope.quality)
          [tier, yield(Nabu::Query::TierScope.bounded(part, snapshot, print))]
        end
      end

      def tier_parts_line(parts)
        "of them in the core #{parts.fetch('core')}, in the print tier #{parts.fetch('print')}"
      end

      # The tier a scoped lane (its own index over a listed set of sources)
      # reads: the sources of +scope_slugs+ in the asked tier, composed
      # with --axis — nil when the tier narrows nothing for this lane (all
      # of its sources are in the tier), [] when none is.
      def scoped_lane_sources(scope, registry, scope_slugs, axis_slugs)
        Nabu::Query::TierScope.scoped_sources(scope, registry.tier_slugs("print"), scope_slugs, axis_slugs)
      end

      # The scoped lane's read as its run keywords ({ sources:,
      # exclude_sources: }, TierScope.scoped_read): a core read of a lane
      # holding print sources leaves those out rather than naming every
      # core source.
      def scoped_lane_read(scope, registry, scope_slugs, axis_slugs)
        Nabu::Query::TierScope.scoped_read(scope, registry.tier_slugs("print"), scope_slugs, axis_slugs)
      end

      # The reader's --quality / --min-quality as the catalogue filter the
      # tier scope carries (Nabu::TextQuality.filter; {} when neither is
      # given). An unknown value is refused naming the set.
      def reader_quality_filter(registry, command: "search")
        registry.quality_filter(quality: options[:quality], min: options[:min_quality])
      rescue Nabu::Error => e
        raise Thor::Error, "#{command}: --quality: #{e.message}"
      end

      # The footer line naming the text qualities kept, when asked.
      def say_quality_kept
        wanted = Nabu::TextQuality.wanted(quality: options[:quality], min: options[:min_quality]) or return

        say "text quality: #{wanted.empty? ? 'none (the asked qualities leave nothing)' : wanted.join(', ')}"
      end

      # Was a quality restriction asked for?
      def quality_asked?
        !Nabu::TextQuality.blank?(options[:quality]) || !Nabu::TextQuality.blank?(options[:min_quality])
      end

      # Refuse --quality beside a lane that does not read it (+lane+: the
      # flag's name) — a sentence, never a silent drop.
      def quality_lane_refused!(command, lane)
        return unless quality_asked?

        raise Thor::Error, "#{command}: --quality and --min-quality restrict the plain text, lemma, near, " \
                           "scan, count and browse lanes; --#{lane} reads a lane of its own — drop them"
      end

      # The show header's text-quality field ("   text: raw-ocr"), every
      # label including edited (a card states it); "" when none.
      def show_quality(slug)
        quality = source_text_qualities[slug.to_s]
        quality ? "   text: #{quality}" : ""
      end

      # { source slug => text-quality label } from the registry, for the
      # labels a hit carries (Query::RecordLabels); {} when the registry
      # cannot be read.
      def source_text_qualities
        Nabu::TierList.load(Nabu::Config.load.sources_path).text_qualities
      rescue Nabu::Error, SystemCallError
        {}
      end
    end
  end
end
