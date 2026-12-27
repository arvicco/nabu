# frozen_string_literal: true

# Nabu::MCP::Tools — the nabu_lemma tool. A partial of
# lib/nabu/mcp/tools.rb, the registry that loads it.
require_relative "lemma_page"

module Nabu
  module MCP
    class Tools
      LEMMA_DESCRIPTION =
        "A lemma's attestation profile over time — the `nabu lemma` card: first and last attested " \
        "century (each with its date basis), a per-century curve with gold (verified annotation) " \
        "and silver (automatic lemmatization) kept apart, the same by language STAGE (the " \
        "attesting document's lect stage, e.g. grc:koi, lat:cla; null = unstaged), and the top " \
        "sources. Each century and stage carries `per_million` — the lemma's occurrences per " \
        "million running words of the same language(s), century or stage and grade, every source " \
        "(gold, silver, and both as `all`) — and `words`, the denominator itself, so a bigger " \
        "holding never reads as a commoner word: compare RATES across centuries, not counts. " \
        "`unit` says what is counted: \"tokens\" (every token, a lemma repeated inside a passage " \
        "counted each time; each grade's `tokens` is the numerator, `occurrences` the passages) " \
        "or \"passage attestations\" (one distinct lemma in one passage, while the lemma index " \
        "predates its token counts); `basis` states it and the share of words in dated documents. " \
        "`lemma` folds like " \
        "nabu_search's lemma; `language` scopes to one language (recommended). Read from " \
        "precompiled rollups — instant; aggregate counts only (no texts — nabu_search with " \
        "`lemma` reads the attestations). When the denominators are not built the counts stand " \
        "alone and `denominators` says so. Beside the card: `forms` (the lemma's spellings as the index " \
        "folds them, with passages, every language), the `dictionaries` that hold the form, " \
        "`language_names`, and — for a typed form that is no lemma — `form_of`, the lemma(s) it is a " \
        "form of. `earliest` N adds the N earliest attesting passages, oldest first, each with its date " \
        "and basis (slower: about a second on a common lemma)."

      LEMMA_SCHEMA = {
        type: "object",
        properties: {
          lemma: { type: "string", description: "The dictionary form (λόγος, hostis)." },
          language: { type: "string", description: "Scope to one language code (grc, lat…)." },
          earliest: { type: "integer", minimum: 1, maximum: 20,
                      description: "Also return the N earliest attesting passages, oldest first (1–20)." }
        },
        required: ["lemma"],
        additionalProperties: false
      }.freeze

      # What a rate counts, by the card's unit (Query::LemmaProfile::Rate).
      LEMMA_UNITS = { tokens: "tokens", attestations: "passage attestations" }.freeze

      LEMMA_WORDS = {
        tokens: "a running word: every lemmatized token — every token counts, a lemma repeated inside a " \
                "passage counts each time, in the numerator and the denominator alike; punctuation is not " \
                "a word",
        attestations: "one lemma attestation: one distinct lemma in one passage (a lemma repeated inside a " \
                      "passage counts once, in the numerator and the denominator alike) — the token counts " \
                      "arrive with the next full rebuild of the lemma index"
      }.freeze

      # The corpus states that carry no profile (a payload, never isError).
      LEMMA_STATE_NOTES = {
        absent: "the lemma rollups are not in this catalog yet — the next nabu rebuild builds them",
        unbuilt: "the lemma rollup is not built yet — `bundle exec rake builders:refresh` builds it"
      }.freeze

      private

      # nabu_lemma: Query::LemmaProfile under an MCP shape. An absent or
      # unbuilt rollup is a corpus STATE (a JSON state payload, never isError).
      def lemma_profile(args)
        form = string_arg(args, "lemma") or
          raise InvalidArguments, "nabu_lemma needs a lemma (a dictionary form)"
        lemma_page_earliest_arg(args)
        catalog = resolve(@catalog) or return note(NO_CORPUS_NOTE)
        result = Query::LemmaProfile.new(catalog: catalog).run(form, language: string_arg(args, "language"))
        state = LEMMA_STATE_NOTES[result.status]
        return json(type: "lemma", lemma: form, status: result.status.to_s, note: state) if state

        json(lemma_payload(result).merge(lemma_page_fields(catalog, result, args)))
      end

      def lemma_payload(result)
        {
          type: "lemma", lemma: result.form, language: result.language, languages: result.languages,
          status: result.status.to_s,
          first: result.first && { century: result.first.label, bases: result.first.bases },
          last: result.last && { century: result.last.label, bases: result.last.bases },
          curve: result.curve.map do |point|
            lemma_rate_row(point, century: point.label, bases: point.bases, index: point.century)
          end,
          stages: result.stages.map { |point| lemma_rate_row(point, stage: point.stage) },
          sources: result.sources.map { |share| { source: share.slug, gold: share.gold, silver: share.silver } },
          denominators: result.denominators.to_s,
          unit: LEMMA_UNITS.fetch(result.unit),
          basis: lemma_basis(result)
        }
      end

      def lemma_rate_row(point, **head)
        row = head.merge(gold: point.gold, silver: point.silver)
        return row if point.words.nil?

        row.merge(words: point.words,
                  per_million: %i[gold silver all].to_h { |grade| [grade, point.per_million(grade)&.round(1)] })
      end

      def lemma_basis(result)
        return nil unless result.denominators == :ok

        {
          word: LEMMA_WORDS.fetch(result.unit),
          denominator: "lemmatized words of the same language(s), century or stage and grade, every source",
          dated: "a century is the midpoint of the document's date envelope; undated documents form the " \
                 "undated row",
          dated_share: %i[gold silver].to_h { |grade| [grade, result.dated_share(grade)&.round(4)] }
        }
      end
    end
  end
end
