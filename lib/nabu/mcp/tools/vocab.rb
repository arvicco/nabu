# frozen_string_literal: true

require_relative "../../query/vocab"
require_relative "../../query/char_vocab"
require_relative "../../query/century"
require_relative "../../query/range"

# Nabu::MCP::Tools — the nabu_vocab tool. A partial of
# lib/nabu/mcp/tools.rb, the registry that loads it.
module Nabu
  module MCP
    class Tools
      VOCAB_DESCRIPTION =
        "The vocabulary of a text — the CLI's `nabu vocab URN`: the lemma profile of one document, a " \
        "citation range or a passage (urn:…:hdt:1.1-1.100): the tokens carrying a lemma, the distinct " \
        "lemmas, the most DISTINCTIVE vocabulary (over-represented here against the library, ranked by " \
        "a log-odds z-score with an informative prior — each row with its count here and in the " \
        "library) and the hapax legomena. Lemmas come from gold treebank annotation or, labelled, from " \
        "an automatic lemma layer (then counted once per passage and compared with the same language's " \
        "layer). A text with no lemmas says so and names the languages that profile. `chars: true` " \
        "gives the character-grain profile of a Han-script document instead (its commonest characters " \
        "and hapax; `coverage` measures it against a character set). `by_century: true` gives the " \
        "dated library by century instead — or, with `query`, the dated documents attesting the query " \
        "per century and, for one word or one prefix (στρατηγ*), its rate per million words; it " \
        "composes with lang, license, from/to/century, place and tier. The record names the text's " \
        "license_class and source — PRESERVE them when quoting. research_private/restricted texts " \
        "are withheld unless include_restricted is true."

      VOCAB_SCHEMA = {
        type: "object",
        properties: {
          urn: { type: "string",
                 description: "A document, citation-range or passage urn to profile; not with by_century." },
          limit: { type: "integer", minimum: 1, maximum: 50, default: 20,
                   description: "Distinctive lemmas (or characters) and hapax spellings listed." },
          chars: { type: "boolean", default: false,
                   description: "Character-grain profile of a Han-script document instead of lemmas." },
          coverage: { type: "string",
                      description: "With chars: a character set; how much of the document it covers and the " \
                                   "commonest characters outside it." },
          by_century: { type: "boolean", default: false,
                        description: "The dated library per century (with query: the documents attesting it)." },
          query: { type: "string",
                   description: "With by_century: a text query plotted across centuries (στρατηγ, στρατηγ*)." },
          lang: { type: "string", description: "With by_century: one language code." },
          license: { type: "string", enum: LICENSE_CLASSES, description: "With by_century: one licence class." },
          from: { type: "integer", description: "With by_century: earliest year, signed (-300 = 300 BCE)." },
          to: { type: "integer", description: "With by_century: latest year, signed." },
          century: { type: "integer", description: "With by_century: one century, signed (6, -2)." },
          place: { type: "string", description: "With by_century: provenance LIKE pattern (oxyrhynch%)." },
          tier: { type: "string", enum: Query::TierScope::TIERS,
                  description: "With by_century: core (default), print (the printed books of 1500–1800) or all." },
          include_restricted: INCLUDE_RESTRICTED_SCHEMA
        },
        additionalProperties: false
      }.freeze

      # census: 200000, 2026-12-29, tokens — model-context norms (H5/H6, tools.rb)
      VOCAB_MAX_LIMIT = 50
      # The by_century arguments, which a profile of one text does not take.
      # const: the CLI's --by-century composition set
      VOCAB_CENTURY_ARGS = %w[query lang license from to century place tier].freeze
      # The gold-bearing languages named when a text holds no lemmas.
      # const: a render bound, the command line's compact list
      VOCAB_GOLD_LANGUAGES = 8
      VOCAB_NO_TIMELINE_NOTE = "no timeline in this library yet (the catalogue predates it) — it comes with " \
                               "the next `nabu rebuild`"

      private

      def vocab(args)
        return vocab_by_century(args) if args["by_century"] == true

        given = VOCAB_CENTURY_ARGS.reject { |key| args[key].nil? }
        raise InvalidArguments, "#{given.join(', ')} ride by_century; a urn profiles its own text" unless given.empty?

        urn = string_arg(args, "urn") or raise InvalidArguments, "nabu_vocab needs a urn (or by_century: true)"
        coverage = string_arg(args, "coverage")
        raise InvalidArguments, "coverage rides chars: true" if coverage && args["chars"] != true

        catalog = resolve(@catalog) or return note(NO_CORPUS_NOTE)
        document = vocab_document(catalog, urn) or return urn_not_found(urn)
        return withheld(urn, document[:license_class]) if withhold?(document[:license_class],
                                                                    args["include_restricted"] == true)

        limit = clamp(args["limit"], default: Query::Vocab::DEFAULT_LIMIT, max: VOCAB_MAX_LIMIT)
        licence = { license_class: document[:license_class], source: document[:source] }
        return vocab_chars(catalog, urn, limit, coverage, licence) if args["chars"] == true

        fulltext = resolve(@fulltext)
        return note(LEMMA_REBUILDING_NOTE) unless fulltext&.table_exists?(Store::Indexer::LEMMA_TABLE)

        profile = Query::Vocab.new(catalog: catalog, fulltext: fulltext).run(urn, limit: limit)
        json(vocab_payload(profile, limit).merge(licence))
      rescue Query::Vocab::NotFound
        urn_not_found(urn)
      rescue Query::Range::Error => e
        raise InvalidArguments, e.message
      end

      def vocab_payload(profile, limit)
        payload = { type: "vocab", urn: profile.urn, title: profile.title, language: profile.language,
                    scope: profile.kind.to_s, passages: profile.passages }
        return payload.merge(vocab_no_lemmas(profile)) if profile.total_tokens.zero?

        layer = profile.unit == :passage
        payload.merge(
          lemmas_from: layer ? "a lemma layer" : "annotation",
          lemma_tier: profile.lemma_tier, counted_per: layer ? "passage" : "token",
          annotated_passages: profile.annotated_passages, lemma_count: profile.total_tokens,
          distinct_lemmas: profile.distinct_lemmas,
          distinctive: profile.distinctive.map do |entry|
            { lemma: entry.lemma, here: entry.doc_count, library: entry.corpus_freq, z: entry.score.round(2) }
          end,
          hapax_count: profile.hapax_count, hapax: profile.hapax.first(limit),
          note: vocab_note(profile, layer)
        ).compact
      end

      def vocab_note(profile, layer)
        if layer
          language, = profile.reference
          return "counted once per passage: the layer gives each passage its lemmas, not each word; " \
                 "compared with the #{language} passages carrying the same layer across the library" \
                 "#{'; the lemmas are automatic, not checked by hand' if profile.lemma_tier != 'gold'}"
        end
        clause = profile.lemma_tier == "silver" ? "silver (automatic) lemmas — counts are not gold attestation; " : ""
        "#{clause}distinctive = over-represented here against the gold corpus (log-odds z); here = tokens in " \
          "this text, library = passages of the corpus attesting the lemma; hapax = lemmas attested once here"
      end

      def vocab_no_lemmas(profile)
        { lemma_count: 0,
          gold_languages: profile.gold_languages.first(VOCAB_GOLD_LANGUAGES).map do |language, rows|
            { language: language, lemma_rows: rows }
          end,
          note: "no lemmas — this text is not lemmatized (0 of #{profile.passages} passages carry one); gold " \
                "lemmas come from the treebank shelves and the ORACC cuneiform layer — gold_languages names " \
                "where a profile works" }
      end

      def vocab_chars(catalog, urn, limit, coverage, licence)
        profile = Query::CharVocab.new(catalog: catalog).run(urn, limit: limit, coverage: coverage)
        return note("#{urn} is not a document — chars profiles a whole document") if profile.nil?

        payload = { type: "vocab_chars", urn: profile.urn, title: profile.title, language: profile.language,
                    passages: profile.passages, characters: profile.total, distinct: profile.distinct,
                    top: profile.top.map { |row| { char: row.char, count: row.count } },
                    hapax_count: profile.hapax_count, hapax: profile.hapax }
        if profile.total.zero?
          payload[:note] = "no Han characters in this document — the character profile is for sinograph texts"
        end
        if (cov = profile.coverage)
          payload[:coverage] = { set_size: cov.charset_size, occurrence_percent: cov.occurrence_pct,
                                 distinct_inside: cov.distinct_covered, distinct_total: cov.distinct_total,
                                 strangers: cov.strangers.map { |row| { char: row.char, count: row.count } } }
        end
        json(payload.merge(licence))
      rescue Nabu::Error => e
        raise InvalidArguments, e.message
      end

      # { license_class:, source: } of the document behind +urn+ (a
      # document, a passage or a citation range), or nil.
      def vocab_document(catalog, urn)
        base = catalog[:documents].join(:sources, id: Sequel[:documents][:source_id])
                                  .select(Sequel[:sources][:slug].as(:source), license_expr.as(:license_class))
        found = base.where(Sequel[:documents][:urn] => urn).first
        found ||= base.join(:passages, document_id: Sequel[:documents][:id])
                      .where(Sequel[:passages][:urn] => urn).first
        return found if found

        slice = Query::Range.new(catalog: catalog).resolve(urn)
        slice && base.where(Sequel[:documents][:id] => slice.document_id).first
      end

      # The dated library by century (Query::Century), or a text query
      # across it — the command line's `vocab --by-century`.
      def vocab_by_century(args)
        given = %w[urn chars coverage].reject { |key| args[key].nil? || args[key] == false }
        raise InvalidArguments, "by_century reads the dated library, not #{given.join(', ')}" unless given.empty?

        query = string_arg(args, "query")
        license = license_arg(args)
        if license && EXCLUDED_LICENSE_CLASSES.include?(license) && args["include_restricted"] != true
          return note("license class #{license} is excluded by default from this surface; pass " \
                      "include_restricted: true to count it deliberately")
        end
        from, to, place = search_date(args)
        catalog = resolve(@catalog) or return note(NO_CORPUS_NOTE)
        return note(VOCAB_NO_TIMELINE_NOTE) unless catalog.table_exists?(:document_axes)

        fulltext = resolve(@fulltext)
        return note(REBUILDING_NOTE) if query && fulltext.nil?

        tier = lane_tier_scope(args, nil, catalog, bounded: false)
        result = Query::Century.new(catalog: catalog, fulltext: fulltext)
                               .run(query: query, lang: string_arg(args, "lang"), license: license, from: from,
                                    to: to, place: place, tier: tier)
        payload = { type: "vocab_by_century", query: query }.compact.merge(by_century_payload(result))
        payload[:tier] = tier.tier if tier
        json(payload)
      end
    end
  end
end
