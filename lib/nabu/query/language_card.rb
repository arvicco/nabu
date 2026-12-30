# frozen_string_literal: true

require_relative "../certainty"
require_relative "../timeline"
require_relative "../lect_dossiers"
require_relative "../lects"

module Nabu
  module Query
    # `nabu language CODE` as a record: the card the command prints, built
    # once for the command line and the assistant's tool (and so for the
    # pages of `nabu server`). Four layers, each present only when held:
    #
    # - the NAME and FAMILY (the catalog's language records — the local
    #   dossier shelf and the kaikki census — over the published overlay of
    #   nabu-data, the registry's name last), and the line of DESCENT
    #   through the nabu-lects registry, code → root;
    # - the curated NOTE (the dossier's context; a code without one falls
    #   back to its family's, said so), the accreted lanes and the
    #   per-source witness notes;
    # - what the library HOLDS (LanguageInfo#relevance: documents,
    #   passages, gold lemma rows, the dictionaries on its shelf, the
    #   etymology edges), and the research desks whose sources hold it;
    # - what it holds INSIDE documents of another language: each document
    #   with its passages in the code and the parts it names (LanguageInfo
    #   #passages_inside — the hyangga inside Literary Chinese books);
    # - the STAGE LADDER: every registered stage with its band and the
    #   documents filed under it, the registers beside them, and the
    #   documents filed under the bare code (unstaged).
    #
    # Inputs are injected (the query-object contract): +languages+ a
    # Nabu::Languages, +info+ a LanguageInfo (nil = no catalog), +lects+ a
    # Nabu::Lects (nil = registry not synced), +dossiers+ the published
    # overlay (Nabu::LanguageDossiers, nil when absent), +registry+ the
    # source registry (nil = no desks line).
    class LanguageCard
      Ancestor = Data.define(:code, :name)
      # One rung: +id+ the lect id (lat:med), +tag+ its stage (med), +band+
      # [from, to] signed years (nil when the registry gives none), +circa+
      # true when the band is approximate, +reconstructed+ true for a
      # reconstructed stage, +documents+ the documents filed under it.
      Stage = Data.define(:id, :tag, :name, :band, :circa, :reconstructed, :documents)
      # One register (lat/ecc): +passages_inside+ counts its passages held
      # inside documents of another language.
      Register = Data.define(:id, :tag, :name, :documents, :passages_inside)
      # A collection that reads this code as another lect (vulgate: lat as
      # lat:late/ecc).
      Reading = Data.define(:source, :lect, :name)
      Card = Data.define(:code, :name, :family, :family_hint, :descent, :context, :context_family, :extras,
                         :witnesses, :readings, :relevance, :dictionary_pointer, :stages, :registers,
                         :unstaged, :axes, :inside)

      def initialize(languages:, info:, lects: nil, dossiers: nil, registry: nil)
        @languages = languages
        @info = info
        @lects = lects
        @dossiers = dossiers
        @registry = registry
      end

      # The card of +code+, or nil when the library knows nothing of it
      # (no name, note, holding, registry node or overlay row) — the
      # command's "unknown here".
      def card(code)
        code = code.to_s.strip
        overlay = @dossiers&.dossier(code)
        fallback = @languages.family_fallback(code)
        relevance = @info&.relevance(code, lects: @lects)
        record = @lects&.lect(code)
        readings = collection_readings(code)
        name = @languages.name(code) || overlay&.name || record&.name
        context = @languages.context(code) || overlay&.context
        extras = @languages.extra_notes(code)
        extras = overlay.extras.merge(extras) if overlay
        stages = @lects&.stages_of(code) || []
        inside = @info ? @info.passages_inside(code) : []
        return nil unless name || context || (relevance && !relevance.empty?) || extras.any? || stages.any? ||
                          record || overlay || readings.any? || inside.any?

        rungs, registers, unstaged = ladder(code)
        Card.new(
          code: code, name: name, family: @languages.family(code) || overlay&.family,
          family_hint: fallback && [fallback.code, fallback.name].compact,
          descent: self.class.descent(code, @lects).map { |id| Ancestor.new(code: id, name: @lects.lect(id)&.name) },
          context: context, context_family: context ? nil : fallback&.context,
          extras: extras.except(Nabu::LectDossiers::KIND),
          witnesses: @languages.witnesses(code).to_a, readings: readings,
          relevance: relevance,
          dictionary_pointer: relevance && relevance.shelves.empty? ? @info.dictionary_pointer(code) : nil,
          stages: rungs, registers: registers, unstaged: unstaged,
          axes: self.class.axes(code, @info, @registry),
          inside: inside
        )
      end

      # The registered stages and registers of +code+ with their holdings,
      # and the documents under the bare code: [stages, registers,
      # unstaged]. Empty without the registry or a catalog.
      def ladder(code)
        stages = @lects&.stages_of(code) || []
        varieties = @lects&.varieties_of(code) || []
        return [[], [], 0] if @info.nil? || (stages.empty? && varieties.empty?)

        totals, variety_totals = self.class.ladder_totals(code, @lects, @info)
        inside = self.class.passage_only_variety_totals(code, @lects, @info)
        rungs = stages.map do |stage|
          Stage.new(id: stage.id, tag: stage.stage, name: stage.name, band: stage.band,
                    circa: Nabu::Certainty.tier(:band_note, stage.band_note) == "probable",
                    reconstructed: stage.mode == :reconstructed, documents: totals[stage.id].to_i)
        end
        registers = varieties.map do |variety|
          Register.new(id: variety.id, tag: variety.variety, name: variety.name.split(" — ", 2).last,
                       documents: variety_totals[variety.variety].to_i,
                       passages_inside: inside[variety.variety].to_i)
        end
        [rungs, registers, totals[:unstaged].to_i]
      end

      # The registry's parent arc, code → root, as lect ids (chu → zls →
      # sla → ine-bsl → ine); [] without the registry or a parent. A cycle
      # guard rides belt-and-braces (the registry validator refuses them).
      def self.descent(code, lects)
        return [] unless lects

        chain = []
        seen = { code.to_s => true }
        cursor = code.to_s
        while (parent = lects.parent_of(cursor))
          break if seen[parent]

          seen[parent] = true
          chain << parent
          cursor = parent
        end
        chain
      end

      # The research desks whose dedicated member sources hold +code+, in
      # ratified order; multilingual packs never attribute (the card's
      # standing rule — a pack's union describes no single language).
      def self.axes(code, info, registry)
        return [] unless info && registry && !registry.axes.empty?

        slugs = info.holding_slugs(code).reject { |slug| registry.multilingual?(slug) }
        return [] if slugs.empty?

        registry.axes.each_axis.map(&:name).select { |name| registry.axis_members(name).intersect?(slugs) }
      end

      # [totals, variety_totals]: documents per ladder line (a stage id, a
      # register "code/variety", or :unstaged) and per variety (every
      # carrier, staged or not — the register line's overlay count). Once
      # the lect facet is materialized it is read (it alone sees
      # per-document journal rulings); before that the (language, source)
      # pairs resolve live. Values under another anchor (derom's la-vul →
      # roa:pro) never enter this ladder.
      def self.ladder_totals(code, lects, info)
        totals = Hash.new(0)
        variety_totals = Hash.new(0)
        if info.lect_materialized?
          facet_counts, identity = info.lect_facet_totals(code)
          facet_counts.each { |value, count| tally(code, value, count, totals, variety_totals) }
          totals[:unstaged] += identity if identity.positive?
        else
          info.language_source_pairs.each do |(language, source_slug), count|
            tally(code, lects.resolve(language, source: source_slug), count, totals, variety_totals)
          end
        end
        [totals, variety_totals]
      end

      # A register held only at the PASSAGE grain (the CAB corpus's Pazand
      # blocks inside Avestan documents) — {variety => passages}, resolved
      # per (code, source) like the pairs path.
      def self.passage_only_variety_totals(code, lects, info)
        return {} unless lects

        totals = Hash.new(0)
        info.passage_only_pairs.each do |(language, source_slug), passages|
          match = Nabu::Lects.parse_id(lects.resolve(language, source: source_slug))
          next unless match && match[:anchor] == code.to_s && match[:variety]

          totals[match[:variety]] += passages
        end
        totals
      end

      # Stage wins (lat:late/ecc counts under lat:late); a stage-less
      # variety is a register line; everything else is unstaged.
      def self.tally(code, value, count, totals, variety_totals)
        match = Nabu::Lects.parse_id(value)
        return unless match && match[:anchor] == code.to_s

        key = if match[:stage] then "#{code}:#{match[:stage]}"
              elsif match[:variety] then "#{code}/#{match[:variety]}"
              else :unstaged
              end
        totals[key] += count
        variety_totals[match[:variety]] += count if match[:variety]
      end
      private_class_method :tally

      private

      def collection_readings(code)
        return [] unless @lects

        @lects.override_sources(code).map do |source, lect_id|
          Reading.new(source: source, lect: lect_id, name: @lects.lect(lect_id)&.name)
        end
      end
    end
  end
end
