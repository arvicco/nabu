# frozen_string_literal: true

require_relative "../../query/kind_census"

# Nabu::MCP::Tools — the nabu_kind tool. A partial of
# lib/nabu/mcp/tools.rb, the registry that loads it.
module Nabu
  module MCP
    class Tools
      KIND_DESCRIPTION =
        "The kind axis — the CLI's `nabu kind census`: what KINDS of document the library holds. " \
        "Upstream genre vocabularies fold onto the library's cross-corpus classes (funerary, legal, " \
        "literary/narrative…); the census gives every class family with its documents and the sources " \
        "holding it, beside the honesty buckets — `unknown` (upstream's own \"cannot determine\") and " \
        "`unmapped` (values awaiting a fold rule) — the open-vocabulary values no rule covers, and the " \
        "unclassified remainder (sources whose records carry nothing genre-shaped). Counts only, read " \
        "from precompiled tables: filter texts by class with nabu_search `kind` (a family prefix, " \
        "funerary or literary/narrative). `unmapped: true` lists the raw upstream values awaiting a " \
        "rule, per source; `uncovered: true` the open-vocabulary values no rule covers — both by " \
        "document count, the largest first, `limit` rows with the total beside. `class` (letter, " \
        "funerary…) names the sources holding that class, each with its documents, the largest first."

      KIND_SCHEMA = {
        type: "object",
        properties: {
          class: { type: "string",
                   description: "A class family (letter, legal, funerary…; a sub-class answers by its " \
                                "family): the sources holding it, each with its documents, instead of the " \
                                "census." },
          unmapped: { type: "boolean", default: false,
                      description: "List the raw upstream values with no fold rule, per source, instead of " \
                                   "the census." },
          uncovered: { type: "boolean", default: false,
                       description: "List the open-vocabulary values no rule covers, per source, instead of " \
                                    "the census." },
          limit: { type: "integer", minimum: 1, maximum: 200, default: 50,
                   description: "Rows listed by unmapped or uncovered (the total is given beside)." }
        },
        additionalProperties: false
      }.freeze

      # census: 200000, 2026-12-29, tokens — model-context norms (H5/H6, tools.rb)
      KIND_DEFAULT_LIMIT = 50
      KIND_MAX_LIMIT = 200

      KIND_UNBUILT_NOTE = "the kind census is not built in this library yet — it comes with the next " \
                          "`nabu sync` or `nabu rebuild`"

      private

      def kind_census(args)
        unmapped = args["unmapped"] == true
        uncovered = args["uncovered"] == true
        klass = string_arg(args, "class")
        if [unmapped, uncovered, klass].count(&:itself) > 1
          raise InvalidArguments, "give one of class, unmapped or uncovered"
        end

        catalog = resolve(@catalog) or return note(NO_CORPUS_NOTE)
        census = Query::KindCensus.new(catalog: catalog)
        return kind_class(census, klass) if klass

        limit = clamp(args["limit"], default: KIND_DEFAULT_LIMIT, max: KIND_MAX_LIMIT)
        return json(kind_worklist("unmapped", census.unmapped_worklist, limit)) if unmapped

        if uncovered
          worklist = census.uncovered_worklist(limit: limit)
          return json(kind_worklist("uncovered", worklist.rows, limit, total: worklist.total))
        end

        report = census.run or return note(KIND_UNBUILT_NOTE)
        json(kind_payload(report))
      end

      def kind_payload(report)
        total = report.classified_documents + report.unclassified_documents
        share = total.zero? ? 0 : (100.0 * report.classified_documents / total).round(1)
        { type: "kinds",
          classes: report.classes.map { |row| { class: row.head, documents: row.documents, sources: row.sources } },
          unknown_documents: report.unknown_documents, unmapped_documents: report.unmapped_documents,
          uncovered: { values: report.uncovered_values, documents: report.uncovered_documents,
                       sources: report.uncovered_sources },
          unclassified: { sources: report.unclassified_sources, documents: report.unclassified_documents },
          classified_documents: report.classified_documents, classified_share: share,
          note: "unknown = upstream's own \"cannot determine\"; unmapped = values awaiting a fold rule " \
                "(unmapped: true lists them); uncovered = open-vocabulary values no rule covers, which " \
                "mint no class (uncovered: true lists them); unclassified = sources carrying nothing " \
                "genre-shaped. A search's kind filter reads the texts of a class." }
      end

      # One class family's sources, the largest first; a class no source
      # holds is said in words with the classes held.
      def kind_class(census, klass)
        rows = census.class_sources(klass)
        if rows.empty?
          report = census.run or return note(KIND_UNBUILT_NOTE)
          return note("no document of the class #{klass.inspect} is held; the classes held: " \
                      "#{report.classes.map(&:head).join(', ')}")
        end

        json({ type: "kind_class", class: klass.split("/").first, documents: rows.sum(&:documents),
               rows: rows.map { |row| { source: row.slug, documents: row.documents } } })
      end

      def kind_worklist(view, rows, limit, total: rows.size)
        shown = rows.first(limit)
        payload = { type: "kind_#{view}", total: total,
                    rows: shown.map { |row| { source: row.slug, value: row.raw, documents: row.documents } } }
        payload[:note] = "showing #{shown.size} of #{total}" if shown.size < total
        payload
      end
    end
  end
end
