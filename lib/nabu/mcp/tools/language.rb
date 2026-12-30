# frozen_string_literal: true

require_relative "../../query/language_census"
require_relative "../../query/date_basis"

# Nabu::MCP::Tools — the nabu_language tool. A partial of
# lib/nabu/mcp/tools.rb, the registry that loads it.
module Nabu
  module MCP
    class Tools
      LANGUAGE_DESCRIPTION =
        "The language desk — the CLI's `nabu language CODE`: what a language code IS and what the library " \
        "holds in it. The card gives the name, the family and the line of descent through the nabu-lects " \
        "registry (code → root, each ancestor named), the curated note (a code without its own falls back " \
        "to its family's, labelled `note_from_family`), the documents, passages, gold lemma rows, the " \
        "dictionaries on its shelf and the etymology edges, the research desks whose sources hold it, and " \
        "the STAGE LADDER: every registered stage with its band (signed years; `circa` when the band is " \
        "conventional) and the documents filed under it, an empty rung listed with 0, the registers " \
        "beside them, and `unstaged` — the documents under the bare code. Any code the library surfaces " \
        "works, the etymology tail included (zle-ort, gkm). `list: true` instead lists every held " \
        "language (corpus documents, gold lemma rows or a dictionary) with its counts. `curve: true` with " \
        "a code gives its documents and passages per century instead; `mixing: true` (no code) the " \
        "multilingualism census — documents by how many passage languages they hold, the commonest " \
        "mixed inventories, and per source whether the languages run in blocks or interleave. Counts only: " \
        "nabu_search with `lang` reads the texts, nabu_define the dictionaries."

      LANGUAGE_SCHEMA = {
        type: "object",
        properties: {
          code: { type: "string",
                  description: "A language code (lat, chu, grc), a lect id (grc:koi) or an etymology code " \
                               "(zle-ort); not with list." },
          list: { type: "boolean", default: false,
                  description: "List every held language with its counts instead of one card." },
          curve: { type: "boolean", default: false,
                   description: "With a code: its documents and passages per century instead of the card." },
          mixing: { type: "boolean", default: false,
                    description: "The multilingualism census instead (no code)." }
        },
        additionalProperties: false
      }.freeze

      # census: 200000, 2026-12-29, tokens — model-context norms (H5/H6, tools.rb)
      LANGUAGE_MIX_SOURCES = 30

      LANGUAGE_ROLLUP_NOTES = {
        absent: "the per-language rollups are not in this catalogue yet — the next nabu rebuild builds them",
        unbuilt: "the per-language rollups are not built yet — the next refresh of the derived tables builds them"
      }.freeze

      private

      def language(args)
        code = string_arg(args, "code")
        list = args["list"] == true
        return language_census(args, code, list) if args["curve"] == true || args["mixing"] == true
        raise InvalidArguments, "nabu_language needs a code (lat, chu, zle-ort) or list: true" if code.nil? && !list
        raise InvalidArguments, "give a code or list: true, not both" if code && list

        catalog = resolve(@catalog) or return note(NO_CORPUS_NOTE)
        info = Query::LanguageInfo.new(catalog: catalog, fulltext: resolve(@fulltext))
        languages = Nabu::Languages.new(catalog: catalog)
        return json(language_list_payload(catalog, info, languages)) if list

        card = Query::LanguageCard.new(languages: languages, info: info, lects: lects_seam,
                                       dossiers: language_dossiers_seam, registry: @registry).card(code)
        return note(language_miss_note(code, languages)) if card.nil?

        # The label fields the pages colour by; the registry's family code
        # rides as family_code beside the family's name.
        labels = record_labels(catalog).names(code)
        json(language_payload(card).merge(labels.slice(:language_name, :branch))
                                   .merge({ family_code: labels[:family] }.compact))
      end

      # The precompiled per-language rollups (Query::LanguageCensus): one
      # code's curve by century, or the multilingualism census.
      def language_census(args, code, list)
        curve = args["curve"] == true
        raise InvalidArguments, "give curve or mixing, not both" if curve && args["mixing"] == true
        raise InvalidArguments, "curve and mixing are not lists — drop list" if list
        raise InvalidArguments, "curve draws one code — give code (lat, grc)" if curve && code.nil?
        raise InvalidArguments, "mixing is the whole library's census — drop code" if !curve && code

        catalog = resolve(@catalog) or return note(NO_CORPUS_NOTE)
        census = Query::LanguageCensus.new(catalog: catalog)
        result = curve ? census.curve(code, lects: lects_seam) : census.mixing
        state = LANGUAGE_ROLLUP_NOTES[result.status]
        return note(state) if state

        json(curve ? language_curve_payload(result) : language_mixing_payload(result))
      end

      def language_curve_payload(result)
        { type: "language_curve", code: result.code, documents: result.documents, passages: result.passages,
          centuries: result.points.map do |point|
            { century: point.label, documents: point.documents, passages: point.passages,
              date_basis: point.bases.map { |basis| Query::DateBasis.label(basis) } }
          end,
          note: "each document at the midpoint of its date envelope; undated documents last" }
      end

      def language_mixing_payload(result)
        mixed = result.by_size.sum { |size, count| size > 1 ? count : 0 }
        { type: "language_mixing", documents: result.documents, mixed_documents: mixed,
          by_size: result.by_size.map { |size, count| { languages: size, documents: count } },
          inventories: result.inventories.map { |languages, count| { languages: languages, documents: count } },
          sources: result.sources.first(LANGUAGE_MIX_SOURCES).map(&:to_h),
          sources_total: result.sources.size,
          note: "a document's inventory is the languages of its passages; per source, block = each language " \
                "one contiguous run, interleaved = switching back and forth" }
      end

      def language_miss_note(code, languages)
        fallback = languages.family_fallback(code)
        hint = fallback ? " Its family, #{fallback.code}-*, is #{fallback.name || 'known'}." : ""
        "#{code}: the library knows nothing of this code — no text, no dictionary, no etymology edge, no " \
          "name.#{hint} The held languages are listed with list: true."
      end

      def language_payload(card)
        payload = { type: "language", code: card.code, name: card.name, family: card.family,
                    descent: card.descent.map(&:to_h) }
        if card.family.nil? && card.family_hint
          payload[:family_hint] = { code: card.family_hint[0], name: card.family_hint[1] }.compact
        end
        payload[:note] = card.context if card.context
        payload[:note_from_family] = card.context_family if card.context_family
        payload[:extras] = card.extras unless card.extras.empty?
        payload[:witnesses] = card.witnesses.map { |source, text| { source: source, text: text } }
        payload[:readings] = card.readings.map(&:to_h) unless card.readings.empty?
        payload[:holdings] = language_holdings(card)
        payload[:dictionary_pointer] = card.dictionary_pointer if card.dictionary_pointer
        payload.merge(stages: card.stages.map(&:to_h), registers: card.registers.map(&:to_h),
                      unstaged: card.unstaged, axes: card.axes).compact
      end

      def language_holdings(card)
        held = card.relevance
        return nil if held.nil?

        { documents: held.documents, passages: held.passages, lemma_rows: held.lemma_rows,
          automatic_lemma_rows: held.silver_lemma_rows,
          dictionaries: held.shelves.map(&:to_h), etymology_edges: held.reflex_edges,
          sources: held.sources.map { |slug, documents| { source: slug, documents: documents } },
          inside: card.inside.map { |row| language_inside_row(row) } }
      end

      # One document holding passages in the code inside another language.
      def language_inside_row(row)
        { source: row.source, urn: row.urn, title: row.title, language: row.language, passages: row.passages,
          part_kind: row.part_kind, parts: row.parts.empty? ? nil : row.parts }.compact
      end

      def language_list_payload(catalog, info, languages)
        lects = lects_seam
        labels = record_labels(catalog)
        rows = info.held.map do |entry|
          name = lects&.lect(entry.code)&.name ||
                 ([entry.code] + entry.stored).lazy.filter_map { |code| languages.name(code) }.first
          row = { code: entry.code, name: name, documents: entry.documents, lemma_rows: entry.lemma_rows,
                  dictionaries: entry.shelves.size, automatic_lemma_rows: entry.silver_lemma_rows }
          row[:passages_inside] = entry.passages_inside if entry.passages_inside.positive?
          row[:stored_as] = entry.stored unless entry.stored == [entry.code]
          row.merge(labels.names(entry.code).slice(:family, :branch)).compact
        end
        { type: "languages", total: rows.size, rows: rows,
          note: "every language the library holds text, gold lemma rows or a dictionary in; any other code " \
                "(the etymology tail) answers by its code" }
      end

      # The published language-dossier overlay (nabu-data): nil, a loaded
      # Nabu::LanguageDossiers (tests), or :auto — feature-detected per
      # call, memoized once loaded (the lects_seam posture).
      def language_dossiers_seam
        return @language_dossiers unless @language_dossiers == :auto

        loaded = Nabu::LanguageDossiers.load_default
        @language_dossiers = loaded if loaded
        loaded
      end
    end
  end
end
