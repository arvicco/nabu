# frozen_string_literal: true

# Nabu::MCP::Tools — the nabu_collocates tool. A partial of
# lib/nabu/mcp/tools.rb, the registry that loads it.
module Nabu
  module MCP
    class Tools
      COLLOCATES_DESCRIPTION =
        "The strongest collocates of a lemma — the `nabu collocates` ranking: the lemmas found together " \
        "with it, ranked by logDice (Rychlý 2008): 14 + log2(2·f_xy / (f_x + f_y)), f_x the passages " \
        "carrying the lemma, f_y those carrying the collocate, f_xy those carrying both; 14 is the " \
        "ceiling, each point less halves the shared share, and the score does not grow with the size " \
        "of the library. TOGETHER MEANS THE SAME PASSAGE (a verse, sentence or section as the source " \
        "cuts it), not a window of words, so function words rank high — raise `min` to thin them. " \
        "Each row: `together` (passages read holding both), `passages` (the collocate's own passages " \
        "in the language) and `log_dice`. A lemma in more than 10,000 passages is read through an " \
        "evenly spread sample: `read_passages` says how many, and the score scales `together` to all " \
        "`node_passages`. Pass `with` (a collocate) to get the passages holding both lemmas instead — " \
        "the exact count and the first `limit` passages (urn, language, license_class, source, text; " \
        "the full passage is one nabu_show away). `lemma` folds like nabu_search's lemma; `lang` " \
        "is required; `tier` reads gold (checked by hand) or silver (automatic) lemmas only."

      COLLOCATES_DEFAULT_LIMIT = 10
      # census: 200000, 2026-12-26, tokens — model-context norms (H5/H6, tools.rb)
      COLLOCATES_MAX_LIMIT = 50

      COLLOCATES_SCHEMA = {
        type: "object",
        properties: {
          lemma: { type: "string", description: "The dictionary form (λόγος, hostis)." },
          lang: { type: "string", description: "The language code (grc, lat…). Required." },
          with: { type: "string", description: "A collocate: list the passages holding both lemmas." },
          tier: { type: "string", enum: Query::Collocates::TIERS,
                  description: "Read one lemma tier only (default: gold and silver)." },
          min: { type: "integer", minimum: 1,
                 description: "Leave out collocates in fewer passages together (default " \
                              "#{Query::Collocates::DEFAULT_MIN})." },
          limit: { type: "integer", minimum: 1, maximum: COLLOCATES_MAX_LIMIT,
                   description: "Rows (or passages, with `with`) returned (default #{COLLOCATES_DEFAULT_LIMIT})." },
          include_restricted: INCLUDE_RESTRICTED_SCHEMA
        },
        required: %w[lemma lang],
        additionalProperties: false
      }.freeze

      COLLOCATES_TOGETHER = "in the same passage (a verse, sentence or section as the source cuts it), " \
                            "not a window of words"

      COLLOCATES_STATE_NOTES = {
        no_index: LEMMA_REBUILDING_NOTE,
        no_frequencies: "the lemma index predates its frequency table, which the score needs — the next " \
                        "rebuild of the library builds it"
      }.freeze

      private

      # nabu_collocates: Query::Collocates under an MCP shape. A missing
      # index is a corpus STATE (a note, never isError).
      def collocates(args)
        lemma = string_arg(args, "lemma") or raise InvalidArguments, "nabu_collocates needs a lemma"
        language = string_arg(args, "lang") or
          raise InvalidArguments, "nabu_collocates needs a language (grc, lat…)"
        tier = collocates_tier(args)
        catalog = resolve(@catalog) or return note(NO_CORPUS_NOTE)
        fulltext = resolve(@fulltext) or return note(LEMMA_REBUILDING_NOTE)
        limit = clamp(args["limit"], default: COLLOCATES_DEFAULT_LIMIT, max: COLLOCATES_MAX_LIMIT)
        query = Query::Collocates.new(catalog: catalog, fulltext: fulltext)
        head = { lemma: lemma, language: language, language_name: record_labels(catalog).language_name(language) }
        with_grace do
          if (with = string_arg(args, "with"))
            collocate_lines(query, head, with, tier, limit, args["include_restricted"] == true)
          else
            collocate_ranking(query, head, tier, limit, clamp(args["min"], default: Query::Collocates::DEFAULT_MIN,
                                                                           max: Float::INFINITY))
          end
        end
      end

      def collocates_tier(args)
        tier = string_arg(args, "tier")
        return tier if tier.nil? || Query::Collocates::TIERS.include?(tier)

        raise InvalidArguments, "tier is one of #{Query::Collocates::TIERS.join(', ')}"
      end

      def collocate_ranking(query, head, tier, limit, min)
        result = query.run(head[:lemma], language: head[:language], tier: tier, min: min, limit: limit)
        state = COLLOCATES_STATE_NOTES[result.status]
        return note(state) if state

        json(type: "collocates", **head, status: result.status.to_s, tiers: result.tiers,
             node_passages: result.node_passages, read_passages: result.read_passages, sampled: result.sampled?,
             min: result.min, together: COLLOCATES_TOGETHER, measure: "logDice (Rychlý 2008)",
             rows: result.rows.map do |row|
               { lemma: row.lemma, together: row.together, passages: row.frequency, log_dice: row.log_dice.round(2) }
             end)
      end

      def collocate_lines(query, head, with, tier, limit, include_restricted)
        lines = query.lines(head[:lemma], with: with, language: head[:language], tier: tier, limit: limit,
                                          exclude_licenses: include_restricted ? [] : EXCLUDED_LICENSE_CLASSES)
        return note(LEMMA_REBUILDING_NOTE) if lines.status == :no_index

        json(type: "collocate_lines", **head, with: with, status: lines.status.to_s, together: COLLOCATES_TOGETHER,
             total: lines.total, shown: lines.lines.size,
             passages: lines.lines.map do |line|
               { urn: line.urn, language: line.language, license_class: line.license_class, source: line.source,
                 text: truncate(line.text) }
             end)
      end
    end
  end
end
