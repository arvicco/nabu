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
        "is required; `lemma_tier` reads gold (checked by hand) or silver (automatic) lemmas only."

      COLLOCATES_DEFAULT_LIMIT = 10
      # census: 200000, 2026-12-26, tokens — model-context norms (H5/H6, tools.rb)
      COLLOCATES_MAX_LIMIT = 50

      COLLOCATES_SCHEMA = {
        type: "object",
        properties: {
          lemma: { type: "string", description: "The dictionary form (λόγος, hostis)." },
          lang: { type: "string", description: "The language code (grc, lat…). Required." },
          with: { type: "string", description: "A collocate: list the passages holding both lemmas." },
          lemma_tier: { type: "string", enum: Query::Collocates::TIERS,
                        description: "gold or silver: read one lemma tier only (default: both)." },
          tier: { type: "string", enum: Query::Collocates::TIERS + Query::TierScope::TIERS,
                  description: "core, print or all: the index tier word forms are read in (default core); " \
                               "gold or silver here is the old spelling of lemma_tier, read for one release." },
          window: { type: "integer", minimum: 0,
                    description: "Count a collocate only within this many words either side (lemmas: in " \
                                 "the passage's annotation; word forms: default " \
                                 "#{Query::WordCollocates::DEFAULT_WINDOW})." },
          left: { type: "integer", minimum: 0, description: "Words before the node in the window." },
          right: { type: "integer", minimum: 0, description: "Words after the node in the window." },
          words: { type: "boolean",
                   description: "Read word forms (the text as search folds it) instead of lemmas; chosen by " \
                                "itself where no lemma holds the word." },
          measure: { type: "string", enum: Query::Association::COLLOCATION_MEASURES,
                     description: "Word forms: logdice (default), ll (log-likelihood) or mi." },
          source: { type: "string", description: "Word forms: read one source (slug)." },
          from: { type: "integer", description: "Word forms: earliest date, signed year." },
          to: { type: "integer", description: "Word forms: latest date, signed year." },
          century: { type: "integer", description: "Word forms: one century, signed (-4 = 4th c. BCE)." },
          exact: { type: "boolean", description: "Word forms: count the shown rows' totals exactly, within " \
                                                 "the time limit." },
          seed: { type: "integer", description: "Word forms: the samples' seed (default 1)." },
          min: { type: "integer", minimum: 1,
                 description: "Leave out collocates in fewer passages together (default " \
                              "#{Query::Collocates::DEFAULT_MIN})." },
          limit: { type: "integer", minimum: 1, maximum: COLLOCATES_MAX_LIMIT,
                   description: "Rows (or passages, with `with`) returned (default #{COLLOCATES_DEFAULT_LIMIT})." },
          include_restricted: INCLUDE_RESTRICTED_SCHEMA
        },
        required: %w[lemma],
        additionalProperties: false
      }.freeze

      COLLOCATES_TOGETHER = "in the same passage (a verse, sentence or section as the source cuts it), " \
                            "not a window of words; a passage of more than " \
                            "#{Query::Collocates::LONG_PASSAGE} lemmas (a chapter, a page) is left out of the " \
                            "count and of the lemma's own passages".freeze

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
        language = string_arg(args, "lang")
        unless language || (args["words"] == true && args["source"])
          raise InvalidArguments, "nabu_collocates needs a language (grc, lat…)"
        end

        tier = collocates_tier(args)
        catalog = resolve(@catalog) or return note(NO_CORPUS_NOTE)
        fulltext = resolve(@fulltext) or return note(LEMMA_REBUILDING_NOTE)
        limit = clamp(args["limit"], default: COLLOCATES_DEFAULT_LIMIT, max: COLLOCATES_MAX_LIMIT)
        query = Query::Collocates.new(catalog: catalog, fulltext: fulltext)
        head = { lemma: lemma, language: language, language_name: record_labels(catalog).language_name(language) }
        return collocate_words(args, head, catalog, fulltext, limit) if collocates_words?(args) && !args["with"]

        with_grace do
          if (with = string_arg(args, "with"))
            collocate_lines(query, head, with, tier, limit, args["include_restricted"] == true)
          else
            collocate_ranking(query, head, tier, limit, clamp(args["min"], default: Query::Collocates::DEFAULT_MIN,
                                                                           max: Float::INFINITY), args)
          end
        end
      end

      def collocates_tier(args)
        named = lemma_tier_arg(args, Query::Collocates::TIERS)
        return named if args.key?("lemma_tier")

        tier = string_arg(args, "tier")
        return nil if Query::TierScope::TIERS.include?(tier)
        return tier if tier.nil? || Query::Collocates::TIERS.include?(tier)

        raise InvalidArguments, "tier is one of #{(Query::Collocates::TIERS + Query::TierScope::TIERS).join(', ')}"
      end

      def collocate_ranking(query, head, tier, limit, min, args)
        left, right = collocate_window(args)
        result = query.run(head[:lemma], language: head[:language], tier: tier, min: min, limit: limit,
                                         left: left, right: right)
        state = COLLOCATES_STATE_NOTES[result.status]
        return note(state) if state

        if result.status == :unattested
          fallback = "no passage of the language carries the lemma #{head[:lemma]}: read as word forms"
          return collocate_words(args, head, resolve(@catalog), resolve(@fulltext), limit, fallback: fallback)
        end

        json(type: "collocates", **head, status: result.status.to_s, tiers: result.tiers, unit: "lemmas",
             node_passages: result.node_passages, read_passages: result.read_passages, sampled: result.sampled?,
             left_out: result.left_out, min: result.min, together: collocate_together(result),
             measure: "logDice (Rychlý 2008)",
             rows: result.rows.map do |row|
               { lemma: row.lemma, together: row.together, passages: row.frequency, log_dice: row.log_dice.round(2) }
             end)
      end

      def collocate_together(result)
        return COLLOCATES_TOGETHER unless result.window?

        "within #{result.left} words before and #{result.right} after it in the same passage, once per passage"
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
