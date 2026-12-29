# frozen_string_literal: true

require_relative "../../query/word_freq"
require_relative "../../query/word_scope"

# Nabu::MCP::Tools — the nabu_freq tool (the `nabu freq` list). A partial
# of lib/nabu/mcp/tools.rb, the registry that loads it.
module Nabu
  module MCP
    class Tools
      FREQ_DESCRIPTION =
        "The commonest words or lemmas of a language, a source or one document — the `nabu freq` list, " \
        "each with its count and its rate per million. Word forms are counted as the search index folds " \
        "the text (no accents, one case): exact for a document or a scope of up to " \
        "#{Query::WordFreq::SAMPLE} passages, else read through a seeded sample of that many passages " \
        "(`sample` gives its size and seed; the counts are the sample's, the rates read off its words). " \
        "Pass `lemma` for dictionary forms: a language's from the prepared lemma tables (exact; " \
        "`century` narrows), a document's from its passages' lemmas (exact; one attestation per lemma " \
        "per passage). Counts only, no text. A text held in several sources is counted in each.".freeze

      FREQ_DEFAULT_LIMIT = Query::WordFreq::DEFAULT_LIMIT
      # census: 200000, 2026-12-26, tokens — model-context norms (H5/H6, tools.rb)
      FREQ_MAX_LIMIT = 200

      FREQ_SCHEMA = {
        type: "object",
        properties: {
          urn: { type: "string", description: "One document (its urn): its own list." },
          lang: { type: "string", description: "The language code (grc, lat…)." },
          source: { type: "string", description: "One source (slug)." },
          lemma: { type: "boolean", description: "Count lemmas (dictionary forms) instead of word forms." },
          from: { type: "integer", description: "Word forms: earliest date, signed year." },
          to: { type: "integer", description: "Word forms: latest date, signed year." },
          century: { type: "integer", description: "One century, signed (-4 = 4th c. BCE)." },
          lemma_tier: { type: "string", enum: Query::WordFreq::GRADES,
                        description: "gold or silver: lemmas of one tier only." },
          tier: { type: "string", enum: Query::WordFreq::GRADES + Query::TierScope::TIERS,
                  description: "core, print or all (the index tier, default core); gold or silver here is " \
                               "the old spelling of lemma_tier, read for one release." },
          seed: { type: "integer", description: "Word forms: the sample's seed (default 1)." },
          limit: { type: "integer", minimum: 1, maximum: FREQ_MAX_LIMIT,
                   description: "Rows returned (default #{FREQ_DEFAULT_LIMIT})." }
        },
        additionalProperties: false
      }.freeze

      private

      # nabu_freq: Query::WordFreq under an MCP shape.
      def freq(args)
        urn = string_arg(args, "urn")
        language = string_arg(args, "lang")
        source = string_arg(args, "source")
        raise InvalidArguments, "nabu_freq needs a document (urn), a language (lang) or a source" unless
          urn || language || source

        catalog = resolve(@catalog) or return note(NO_CORPUS_NOTE)
        fulltext = resolve(@fulltext) or return note(LEMMA_REBUILDING_NOTE)
        limit = clamp(args["limit"], default: FREQ_DEFAULT_LIMIT, max: FREQ_MAX_LIMIT)
        grade = lemma_tier_arg(args, Query::WordFreq::GRADES)
        result = if args["lemma"] == true
                   freq_lemmas(args, catalog, fulltext, urn: urn, language: language, source: source,
                                                        grade: grade, limit: limit)
                 else
                   raise InvalidArguments, "gold and silver are grades of lemmas: pass lemma" if grade

                   freq_words(args, catalog, fulltext, urn: urn, language: language, source: source, limit: limit)
                 end
        json(freq_payload(result))
      end

      def freq_lemmas(args, catalog, fulltext, urn:, language:, source:, grade:, limit:)
        query = Query::WordFreq.new
        if urn
          result = query.document_lemmas(catalog, fulltext, urn: urn, grade: grade, limit: limit)
          raise InvalidArguments, "no document #{urn}" if result.status == :missing

          return result
        end
        raise InvalidArguments, "a language's lemmas need lang" unless language
        if args.key?("from") || args.key?("to")
          raise InvalidArguments, "lemmas are counted by century: name century, not from/to"
        end

        century = int_arg(args, "century")
        raise InvalidArguments, "there is no century 0" if century&.zero?

        filters = Query::TierScope::TIERS.include?(args["tier"]) || !source ? tier_filters(args, catalog) : {}
        query.lemmas(catalog, language: language, century: century, source: source, grade: grade, limit: limit,
                              filters: filters, fulltext: fulltext)
      end

      def tier_filters(args, catalog)
        lane_tier_scope(args, nil, catalog, bounded: false)&.filters || {}
      end

      def freq_words(args, catalog, fulltext, urn:, language:, source:, limit:)
        from, to = collocate_years(args)
        scope = Query::WordScope.new(catalog: catalog, fulltext: fulltext, lang: language, source: source,
                                     document: urn, from: from, to: to,
                                     tier_scope: urn ? nil : lane_tier_scope(args, source, catalog))
        Query::WordFreq.new.words(scope, limit: limit, seed: int_arg(args, "seed") || Query::WordFreq::DEFAULT_SEED)
      rescue Nabu::Error => e
        raise InvalidArguments, e.message
      ensure
        scope&.close
      end

      def freq_payload(result)
        lemmas = result.mode == :lemmas
        record = { type: "freq", status: result.status.to_s, scope: result.label,
                   unit: lemmas ? "lemmas" : "word forms, as written (counted as the search index folds them)",
                   counted: freq_counted(result), total: result.read_words, distinct: result.distinct,
                   whole: result.whole }
        unless lemmas
          record[:scope_passages] = result.passages.value
          record[:scope_words] = { value: result.size.value, exact: result.size.exact }
          record[:sample] = { passages: result.read_passages, seed: result.seed } unless result.whole
          record[:partial] = result.partial
        end
        record[:copies] = result.copies ||
                          "a text held in several sources is counted in each of them; name a source to read one"
        record.merge(rows: result.rows.map do |row|
          shown = { (lemmas ? :lemma : :word) => row.word, count: row.count, per_million: row.per_million.round(1) }
          row.token ? shown.merge(token: row.token) : shown
        end)
      end

      def freq_counted(result)
        case result.unit
        when :tokens then result.mode == :lemmas ? "running words" : "running words (index tokens)"
        else "lemma attestations (one lemma in one passage)"
        end
      end
    end
  end
end
