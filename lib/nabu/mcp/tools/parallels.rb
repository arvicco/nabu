# frozen_string_literal: true

# Nabu::MCP::Tools — the nabu_parallels tool. A partial of
# lib/nabu/mcp/tools.rb, the registry that loads it.
module Nabu
  module MCP
    class Tools
      PARALLELS_DESCRIPTION =
        "Passage-anchored intertext over the local nabu corpus: give ONE passage urn and get the " \
        "passages that QUOTE or ECHO it — reception discovery, not translation alignment (that is " \
        "nabu_align). Query-time over the same FTS index as nabu_search: the anchor is folded, cut " \
        "into overlapping 4-word grams, each probed as an exact phrase; passages sharing grams are " \
        "ranked by shared-gram count WEIGHTED BY RARITY (a rare shared phrase outweighs common " \
        "function-word grams). Elision is folded across editions (SBLGNT ἐπʼ ≡ Swete ἐπ’), which is " \
        "what lets Matthew 4:4 find LXX Deuteronomy 8:3. Each `hits` entry is one DOCUMENT " \
        "(duplicate witnesses grouped; loci = how many of its passages matched) with its best " \
        "passage urn, score, shared_grams, and the shared PHRASE spans (diacritic-folded — WHAT " \
        "matched; nabu_show gives pristine text). Only the anchor's OWN document is excluded; " \
        "translations self-exclude (no shared folded tokens). When the anchor carries gold treebank " \
        "lemmas, `lemma_echoes` adds passages sharing ≥2 of its RARE lemmas (re-inflected/reordered " \
        "allusion verbatim grams miss). Bounded (default #{PARALLELS_DEFAULT_LIMIT}, max " \
        "#{PARALLELS_MAX_LIMIT}) with an honest note; every hit carries urn, language, license_class, " \
        "and source — PRESERVE the license fields when quoting. `lang`/`license` scope candidates. " \
        "A long passage has its RAREST runs looked up first, within a time allowed; `compared` says how " \
        "many runs and rare words were compared of how many, and a cut-short answer carries " \
        "`partial: true` and says so in its note. A hit's `also` lists its document's other matching " \
        "passages (urn, runs, the longest shared words; `also_total` counts them); texts of the " \
        "anchor's own date follow the earlier ones, flagged `contemporary`, before the later reception. " \
        "`explain: true` adds each hit's per-gram score decomposition (gram → df → weight → " \
        "contribution; rows sum to the score exactly, non-contributing grams as zero rows). Hits and " \
        "lemma echoes carry the label fields where held (language_name, lect, family, date, kind, " \
        "place).".freeze

      PARALLELS_SCHEMA = {
        type: "object",
        properties: {
          urn: { type: "string",
                 description: "The anchor passage urn (from a nabu_search/nabu_show hit) whose " \
                              "quotations and echoes to find." },
          lang: { type: "string",
                  description: "ISO-639-3 passage language filter on the CANDIDATES: grc, lat, chu, …" },
          license: { type: "string", enum: LICENSE_CLASSES,
                     description: "Exact effective license class filter on the candidates." },
          limit: { type: "integer", minimum: 1, maximum: PARALLELS_MAX_LIMIT,
                   default: PARALLELS_DEFAULT_LIMIT,
                   description: "Maximum hits per signal (surface parallels and lemma echoes)." },
          lect: { type: "string",
                  description: "Lect filter on the candidates (nabu-lects module): keep " \
                               "only hits whose resolution is this lect id or a more specific " \
                               "one under it — the same prefix semantics as nabu_search's lect " \
                               "(lect: \"grc:koi\" keeps Koine candidates, drops Classical and " \
                               "bare-grc ones). Errors if the module is not synced on this box." },
          explain: { type: "boolean", default: false,
                     description: "Attach each hit's score decomposition as `explain`: one row " \
                                  "per distinct anchor gram — gram, position, positions (anchor " \
                                  "occurrences), df (probe document frequency), weight (1/df), " \
                                  "contribution, status (shared · not_shared · too_common · " \
                                  "stop · not_compared). Contributions sum to the hit's score EXACTLY; grams " \
                                  "adding nothing are explicit zero rows." },
          include_restricted: INCLUDE_RESTRICTED_SCHEMA
        },
        required: ["urn"],
        additionalProperties: false
      }.freeze

      # const: the other matching passages a hit lists (`also`, best
      # first; `also_total` counts them all) — a render bound.
      PARALLELS_ALSO_SHOWN = 5

      private

      # nabu_parallels (P15-1): the intertext engine, bounded + license-labeled.
      # The anchor urn is echoed back (like nabu_align's ref); candidates are
      # license-filtered exactly like search, so nothing restricted leaks.
      def parallels(args)
        urn = string_arg(args, "urn") or raise InvalidArguments, "nabu_parallels needs a urn (the anchor passage)"
        license = license_arg(args)
        include_restricted = args["include_restricted"] == true
        if license && EXCLUDED_LICENSE_CLASSES.include?(license) && !include_restricted
          return note("license class #{license} is excluded by default from this surface " \
                      "(it must never leak casually); pass include_restricted: true to " \
                      "search it deliberately")
        end

        catalog = resolve(@catalog) or return note(NO_CORPUS_NOTE)
        fulltext = search_index(:text) or return note(REBUILDING_NOTE)

        limit = clamp(args["limit"], default: PARALLELS_DEFAULT_LIMIT, max: PARALLELS_MAX_LIMIT)
        # P59-3: the lect candidate filter, module pre-checked HERE (the
        # search_lect stance) so an absent module is a clean InvalidArguments.
        lect = string_arg(args, "lect")
        lects = nil
        if lect
          lects = lects_seam
          raise InvalidArguments, "lect needs the nabu-lects module — nabu-lects module not synced" unless lects
        end
        # explain: the same engine observed (Query::ParallelsExplain) — every
        # hit additionally decomposed; the plain engine otherwise.
        # Bounded (Query::ParallelsBounded): a long passage's rarest runs
        # first, inside a time allowed — the answer says what it compared.
        engine = args["explain"] == true ? Query::ParallelsBoundedExplain : Query::ParallelsBounded
        result = engine.new(catalog: catalog, fulltext: fulltext, lects: lects || :auto)
                       .run(urn, limit: (limit + 1) * Query::PassageCopies::FOLD_FETCH, lang: args["lang"],
                                 license: license, lect: lect)
        return urn_not_found(urn) if result.nil?

        render_parallels(restricted_out(result, include_restricted), limit: limit, catalog: catalog,
                                                                     fulltext: fulltext)
      end

      # -- parallels internals -----------------------------------------------------

      # The default exclusion BEFORE the fold, so a restricted copy is never
      # named on an "also held in" list.
      def restricted_out(result, include_restricted)
        return result if include_restricted

        result.with(hits: result.hits.reject { |hit| EXCLUDED_LICENSE_CLASSES.include?(hit.license_class) },
                    lemma_echoes: result.lemma_echoes.reject do |echo|
                      EXCLUDED_LICENSE_CLASSES.include?(echo.license_class)
                    end)
      end

      # Copies of one passage folded (Query::PassageCopies): the anchor's
      # under anchor.also_held_in, each hit's under its also_held_in; hits
      # composed before the anchor first (Query::Precedence), flagged
      # composed_earlier.
      def render_parallels(result, limit:, catalog:, fulltext:)
        copies = Query::PassageCopies.new(catalog: catalog, fulltext: fulltext)
        folded = copies.fold_parallels(result)
        groups = folded.groups
        echoes = folded.lemma_echoes
        shown = groups.first(limit)
        shown_echoes = echoes.first(limit)
        sources = sources_by_urn(catalog, (shown.map(&:hit) + shown_echoes).map(&:urn))
        anchor = { urn: result.anchor_urn, document: result.anchor_title }
        anchor[:also_held_in] = folded.anchor_copies.map(&:urn) unless folded.anchor_copies.empty?
        json(
          type: "parallels",
          anchor: anchor,
          gram_count: result.gram_count,
          # Each with its label fields (tools/passage_connections.rb, additive).
          hits: with_urn_labels(catalog, shown.map do |group|
            with_parallels_also(parallels_group_payload(group, sources, folded.earlier), result, group, copies,
                                contemporary: folded.contemporaries.include?(group.hit.urn))
          end),
          lemma_echoes: with_urn_labels(catalog, shown_echoes.map { |echo| lemma_echo_payload(echo, sources) }),
          note: parallels_note(result, hits: groups, echoes: echoes, limit: limit),
          **parallels_compared(result)
        )
      end

      # What the bounded engine compared (additive): the four-word runs and
      # the rare words looked up, each of its total, and `partial: true`
      # when either was cut short (the note says how).
      def parallels_compared(result)
        coverage = result.respond_to?(:coverage) ? result.coverage : nil
        return {} if coverage.nil?

        fields = { compared: { runs: coverage.runs_compared, runs_total: coverage.runs_total,
                               rarest_first: coverage.ranked,
                               rare_words: coverage.lemmas_compared, rare_words_total: coverage.lemmas_total } }
        fields[:partial] = true if coverage.partial?
        fields
      end

      # The bounded engine's additions to a hit (additive): `also`, the
      # other matching passages of its document and its copies' documents
      # (urn, runs, the longest shared words), with `also_total`; and
      # `contemporary: true` for a text of the anchor's own date, ranked
      # after the earlier texts and before the later ones.
      def with_parallels_also(payload, result, group, copies, contemporary:)
        payload[:contemporary] = true if contemporary
        return payload unless result.respond_to?(:also)

        loci, total = Query::ParallelsBounds.group_also(result, group, copies: copies)
        return payload if total.zero?

        shown = loci.first(PARALLELS_ALSO_SHOWN).map { |locus| locus.to_h.slice(:urn, :runs, :words) }
        payload.merge(also: shown, also_total: total)
      end

      def parallels_group_payload(group, sources, earlier)
        payload = parallels_hit_payload(group.hit, sources)
        payload[:also_held_in] = group.others.map(&:urn) unless group.others.empty?
        payload[:composed_earlier] = true if earlier.include?(group.hit.urn)
        payload
      end

      def parallels_hit_payload(hit, sources)
        payload = {
          urn: hit.urn, language: hit.language, license_class: hit.license_class,
          source: sources[hit.urn], document: hit.document_title,
          score: hit.score, shared_grams: hit.shared_gram_count, loci: hit.loci,
          evidence: hit.evidence.first(PARALLELS_EVIDENCE_CAP)
        }
        payload[:evidence_truncated] = true if hit.evidence.size > PARALLELS_EVIDENCE_CAP
        # The explain surface, present-only (explain: true): the additive
        # per-gram decomposition of `score` — rows sum to it exactly.
        payload[:explain] = hit.contributions.map(&:to_h) if hit.respond_to?(:contributions)
        payload
      end

      def lemma_echo_payload(echo, sources)
        { urn: echo.urn, language: echo.language, license_class: echo.license_class,
          source: sources[echo.urn], score: echo.score, shared_lemmas: echo.shared_lemmas }
      end

      def parallels_note(result, hits:, echoes:, limit:)
        return "anchor too short for #{Query::Parallels::GRAM_SIZE}-word grams — no parallels" \
          if result.gram_count.zero?

        partial = result.respond_to?(:coverage) ? result.coverage.sentence : nil
        parts = [
          partial,
          if hits.size > limit
            "more than #{limit} parallels, showing #{limit} — raise limit (max #{PARALLELS_MAX_LIMIT})"
          else
            "#{hits.size} #{hits.size == 1 ? 'parallel' : 'parallels'} from #{result.gram_count} grams"
          end,
          "evidence spans are the diacritic-folded shared phrases (WHAT matched); nabu_show gives pristine text",
          "each hit is one passage held (copies in other sources listed under also_held_in, the " \
          "anchor's own copies under anchor.also_held_in; loci = matching passages of its document); " \
          "hits composed before the anchor — its possible sources — come first, flagged composed_earlier; " \
          "PRESERVE the license fields when quoting",
          admitted_note(result, hits.first(limit))
        ].compact
        unless echoes.empty?
          parts << "lemma_echoes: rare-lemma co-occurrence for re-inflected/reordered allusion " \
                   "(present only when the anchor is gold-lemmatized)"
        end
        parts.join("; ")
      end

      # The rule that let a text of the anchor's own date below the cut
      # onto the page (Query::ParallelsContemporaries), when one shows.
      def admitted_note(result, groups)
        return nil unless result.respond_to?(:admitted)

        shown = groups.any? { |group| result.admitted.include?(group.hit.urn) }
        shown ? result.contemporaries_note : nil
      end
    end
  end
end
