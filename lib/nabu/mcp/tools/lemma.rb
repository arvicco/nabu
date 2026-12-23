# frozen_string_literal: true

# Nabu::MCP::Tools — the nabu_lemma tool. A partial of
# lib/nabu/mcp/tools.rb, the registry that loads it.
module Nabu
  module MCP
    class Tools
      LEMMA_DESCRIPTION =
        "A lemma's attestation profile over time — the `nabu lemma` card: first and last attested " \
        "century (each with its date basis), a per-century curve with gold (verified annotation) " \
        "and silver (automatic lemmatization) kept apart, the same by language STAGE (the " \
        "attesting document's lect stage, e.g. grc:koi, lat:cla; null = unstaged), and the top " \
        "sources. Each century and stage carries `per_million` — attestations per million " \
        "lemmatized words of the same language(s), century or stage and grade, every source " \
        "(gold, silver, and both as `all`) — and `words`, the denominator itself, so a bigger " \
        "holding never reads as a commoner word: compare RATES across centuries, not counts. A " \
        "word is one lemma attestation (one distinct lemma in one passage, the numerator's own " \
        "grain); `basis` states it and the share of words in dated documents. `lemma` folds like " \
        "nabu_search's lemma; `language` scopes to one language (recommended). Read from " \
        "precompiled rollups — instant; aggregate counts only (no texts — nabu_search with " \
        "`lemma` reads the attestations). When the denominators are not built the counts stand " \
        "alone and `denominators` says so."

      LEMMA_SCHEMA = {
        type: "object",
        properties: {
          lemma: { type: "string", description: "The dictionary form (λόγος, hostis)." },
          language: { type: "string", description: "Scope to one language code (grc, lat…)." }
        },
        required: ["lemma"],
        additionalProperties: false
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
        catalog = resolve(@catalog) or return note(NO_CORPUS_NOTE)
        result = Query::LemmaProfile.new(catalog: catalog).run(form, language: string_arg(args, "language"))
        state = LEMMA_STATE_NOTES[result.status]
        return json(type: "lemma", lemma: form, status: result.status.to_s, note: state) if state

        json(lemma_payload(result))
      end

      def lemma_payload(result)
        {
          type: "lemma", lemma: result.form, language: result.language, languages: result.languages,
          status: result.status.to_s,
          first: result.first && { century: result.first.label, bases: result.first.bases },
          last: result.last && { century: result.last.label, bases: result.last.bases },
          curve: result.curve.map { |point| lemma_rate_row(point, century: point.label, bases: point.bases) },
          stages: result.stages.map { |point| lemma_rate_row(point, stage: point.stage) },
          sources: result.sources.map { |share| { source: share.slug, gold: share.gold, silver: share.silver } },
          denominators: result.denominators.to_s,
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
          word: "one lemma attestation: one distinct lemma in one passage (a lemma repeated inside a " \
                "passage counts once, in the numerator and the denominator alike)",
          denominator: "lemmatized words of the same language(s), century or stage and grade, every source",
          dated: "a century is the midpoint of the document's date envelope; undated documents form the " \
                 "undated row",
          dated_share: %i[gold silver].to_h { |grade| [grade, result.dated_share(grade)&.round(4)] }
        }
      end
    end
  end
end
