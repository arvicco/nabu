# frozen_string_literal: true

# Nabu::MCP::Tools — the nabu_keywords tool. A partial of
# lib/nabu/mcp/tools.rb, the registry that loads it.
module Nabu
  module MCP
    class Tools
      KEYWORDS_DESCRIPTION =
        "Keywords of one subcorpus against another — the `nabu keywords` list: the lemmas commoner in " \
        "subcorpus A than in B. A is `lang`, narrowed by `century` (signed: -4 = 4th c. BCE) and " \
        "`source`; B is named by `against` (a century), `against_lang` and `against_source`, which " \
        "compose (at least one). Each row: `in_a`, `in_b` (B's own count), `g2` (log-likelihood, " \
        "Dunning 1993; 10.83 = p < 0.001) and `log_ratio` (Hardie 2014: log2 of A's rate over B's, 1 = " \
        "twice as frequent in A). `reading` states every rule the list was read by: compared like for " \
        "like by lemmatizing source (B's rates re-weighted to A's mix of the sources holding enough " \
        "words on both sides) or compared whole when none is shared; kept only lemmas at or above " \
        "`min_ratio` (default 1) and `min` attestations in A (default 5); closed-class words left out " \
        "(one-letter lemmas by form, and by part of speech where one is held — Latin) unless " \
        "`all_words`; then ranked by G². `unit` says what is counted (passage attestations until the " \
        "lemma index carries running words). Read from the precompiled lemma rollup — aggregate counts " \
        "only, no texts."

      # const: mirrors the command's own row count, so the assistant reads the list a reader reads
      KEYWORDS_DEFAULT_LIMIT = Query::Keywords::DEFAULT_LIMIT
      # census: 200000, 2026-12-26, tokens — model-context norms (H5/H6, tools.rb)
      KEYWORDS_MAX_LIMIT = 50

      KEYWORDS_SCHEMA = {
        type: "object",
        properties: {
          lang: { type: "string", description: "A's language code (grc, lat…). Required." },
          century: { type: "integer", description: "A's century, signed (-4 = 4th c. BCE)." },
          source: { type: "string", description: "A's source slug." },
          against: { type: "integer", description: "B's century, signed." },
          against_lang: { type: "string", description: "B's language code (default: A's)." },
          against_source: { type: "string", description: "B's source slug." },
          lemma_tier: { type: "string", enum: Query::Keywords::GRADES,
                        description: "Read one lemma tier only (default: gold and silver)." },
          tier: { type: "string", enum: Query::Keywords::GRADES,
                  description: "The old spelling of lemma_tier, read for one release." },
          min: { type: "integer", minimum: 1, description: "Fewest attestations in A (default 5)." },
          min_ratio: { type: "number", description: "Lowest log ratio kept (default 1: twice as frequent)." },
          all_words: { type: "boolean", description: "Keep closed-class words (default false)." },
          of: { type: "array", items: { type: "string" },
                description: "A's documents (urns): set documents against documents instead of a language." },
          against_of: { type: "array", items: { type: "string" }, description: "B's documents (urns), with `of`." },
          measure: { type: "string", enum: Query::Association::KEYNESS_MEASURES,
                     description: "With documents: rank by ll (G², default) or logratio." },
          limit: { type: "integer", minimum: 1, maximum: KEYWORDS_MAX_LIMIT,
                   description: "Rows returned (default #{KEYWORDS_DEFAULT_LIMIT})." }
        },
        additionalProperties: false
      }.freeze

      KEYWORDS_STATE_NOTES = {
        absent: "the lemma rollups are not in this catalog yet — the next rebuild of the library builds them",
        unbuilt: "the lemma rollup is not built yet — the next refresh of the library's builders builds it"
      }.freeze

      KEYWORDS_UNITS = { tokens: "running words", attestations: "passage attestations" }.freeze

      private

      # nabu_keywords: Query::Keywords under an MCP shape. An unbuilt rollup
      # is a corpus STATE (a note, never isError).
      def keywords(args)
        return document_keywords(args) if args.key?("of") || args.key?("against_of")

        target, reference = keyword_sides(args)
        catalog = resolve(@catalog) or return note(NO_CORPUS_NOTE)
        grade = lemma_tier_arg(args, Query::Keywords::GRADES)
        if (old = string_arg(args, "tier")) && !Query::Keywords::GRADES.include?(old)
          raise InvalidArguments, "lemma_tier is one of #{Query::Keywords::GRADES.join(', ')}"
        end

        all_words = args["all_words"] == true
        query = Query::Keywords.new(catalog: catalog, fulltext: resolve(@fulltext),
                                    word_classes: (Query::WordClasses.load_for(target.language) unless all_words))
        result = query.run(target: target, reference: reference, grade: grade, all_words: all_words,
                           min: clamp(args["min"], default: Query::Keywords::DEFAULT_MIN, max: Float::INFINITY),
                           min_ratio: args["min_ratio"].is_a?(Numeric) ? args["min_ratio"].to_f : 1.0,
                           limit: clamp(args["limit"], default: KEYWORDS_DEFAULT_LIMIT, max: KEYWORDS_MAX_LIMIT))
        keywords_payload(result, record_labels(catalog))
      end

      def keyword_sides(args)
        language = string_arg(args, "lang") or raise InvalidArguments, "nabu_keywords needs a language (grc, lat…)"
        against = %w[against against_lang against_source].select { |key| args.key?(key) }
        if against.empty?
          raise InvalidArguments, "nabu_keywords needs subcorpus B: against (a century), against_lang or " \
                                  "against_source"
        end
        other = string_arg(args, "against_lang")
        Query::LanguageStage.refuse!(other) if other
        centuries = %w[century against].map { |key| int_arg(args, key) }
        raise InvalidArguments, "there is no century 0" if centuries.include?(0)

        target = Query::Keywords::Side.new(language: language, century: centuries.first,
                                           source: string_arg(args, "source"))
        reference = Query::Keywords::Side.new(language: other || language, century: centuries.last,
                                              source: string_arg(args, "against_source"))
        raise InvalidArguments, "A and B are the same subcorpus" if target == reference

        [target, reference]
      end

      def keywords_payload(result, labels)
        state = KEYWORDS_STATE_NOTES[result.status]
        return note(state) if state
        raise InvalidArguments, "no source #{result.detail}" if result.status == :unknown_source

        head = { type: "keywords", status: result.status.to_s, a: keyword_side(result.a, labels),
                 b: keyword_side(result.b, labels) }
        return json(head.merge(note: "#{result.detail} holds no lemmatized words")) if result.status == :empty

        json(head.merge(unit: KEYWORDS_UNITS.fetch(result.unit), size_a: result.size_a, size_b: result.size_b,
                        grades: result.grades, passing: result.candidates, reading: keyword_reading(result),
                        rows: result.rows.map do |row|
                          { lemma: row.lemma, in_a: row.count_a, in_b: row.count_b, g2: row.g2.round(1),
                            log_ratio: row.log_ratio.round(2) }
                        end))
      end

      # Documents against documents: Query::DocumentKeywords, a document
      # with no lemma read in a lemmatized edition of the same book where
      # the alignment registry knows one (`lemmas_from` names it).
      def document_keywords(args)
        of, against = %w[of against_of].map { |key| urn_list(args, key) }
        raise InvalidArguments, "of and against_of each name one document or more" if of.empty? || against.empty?

        measure = string_arg(args, "measure") || "ll"
        unless Query::Association::KEYNESS_MEASURES.include?(measure)
          raise InvalidArguments, "measure is one of #{Query::Association::KEYNESS_MEASURES.join(', ')}"
        end

        catalog = resolve(@catalog) or return note(NO_CORPUS_NOTE)
        fulltext = resolve(@fulltext) or return note(LEMMA_REBUILDING_NOTE)
        result = Query::DocumentKeywords.new(catalog: catalog, fulltext: fulltext, alignments: resolve(@alignments))
                                        .run(of: of, against: against, measure: measure,
                                             min: clamp(args["min"], default: Query::Keywords::DEFAULT_MIN,
                                                                     max: Float::INFINITY),
                                             limit: clamp(args["limit"], default: KEYWORDS_DEFAULT_LIMIT,
                                                                         max: KEYWORDS_MAX_LIMIT))
        raise InvalidArguments, "no document #{result.missing.join(', ')}" if result.status == :missing

        json(document_keywords_payload(result))
      end

      def urn_list(args, key)
        values = args[key]
        return [] if values.nil?
        raise InvalidArguments, "#{key} is a list of document urns" unless values.is_a?(Array) && values.all?(String)

        values.map(&:strip).reject(&:empty?)
      end

      def document_keywords_payload(result)
        words = result.unit == :words
        side = ->(one) { { documents: one.urns, passages: one.passages, counted: one.attestations } }
        record = { type: "keywords", status: result.status.to_s, a: side.call(result.a), b: side.call(result.b),
                   unit: words ? "running words (no lemma layer covers these documents)" : "passage attestations",
                   measures: "G² (log-likelihood, Dunning 1993) and the log ratio (Hardie 2014)",
                   ranked_by: result.measure == "logratio" ? "log ratio, among G² 3.84 or more" : "G²",
                   lemmas_from: result.lemmas_from.to_h do |urn, choice|
                     [urn, { edition: choice.label, document: choice.urn }]
                   end }
        return record.merge(note: "a side holds no lemmatized passage") if result.status == :empty

        record.merge(passing: result.candidates, min: result.min,
                     rows: result.rows.map do |row|
                       { (words ? :word : :lemma) => row.lemma, in_a: row.count_a, in_b: row.count_b,
                         per_million_a: row.rate_a.round(1), per_million_b: row.rate_b.round(1),
                         g2: row.log_likelihood.round(1), log_ratio: row.log_ratio.round(2) }
                     end)
      end

      def keyword_side(side, labels)
        { language: side.language, language_name: labels.language_name(side.language),
          century: side.century && Nabu::Timeline.century_label(side.century), source: side.source }
      end

      def keyword_reading(result)
        reading = result.reading
        {
          compared: reading.strata ? "like for like" : "whole",
          strata: reading.strata,
          stratum_floor: Query::Keywords::STRATUM_FLOOR,
          min_ratio: reading.min_ratio, min: result.min,
          closed_class: { kept: reading.all_words, by_form: !reading.all_words,
                          by_part_of_speech: reading.classes, left_out: reading.closed },
          ranked_by: "G² (log-likelihood) on A's count against B's count re-weighted to A's mix of " \
                     "lemmatizing sources"
        }
      end
    end
  end
end
