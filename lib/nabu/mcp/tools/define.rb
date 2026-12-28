# frozen_string_literal: true

# Nabu::MCP::Tools — the nabu_define tool. A partial of
# lib/nabu/mcp/tools.rb, the registry that loads it.
module Nabu
  module MCP
    class Tools
      DEFINE_DESCRIPTION =
        "Look up a lemma (dictionary form) in the dictionary shelves nabu holds locally — " \
        "hundreds of lexica across many languages (LSJ, Lewis & Short, Bosworth-Toller, the " \
        "Wiktionary extracts, and far more; the `lang` enum in this schema is the LIVE set of " \
        "shelf languages, nabu_status counts the entries). The Wiktionary RECONSTRUCTION " \
        "shelves (*-pro codes) are included: a LEADING ASTERISK scopes to reconstructions " \
        "(*bogъ), whose entries also list their descendant reflexes with corpus attestation " \
        "counts (nabu_etym walks the same crosswalk from an attested lemma). " \
        "Diacritics optional (μηνις finds μῆνις); `lang` picks a shelf language when the " \
        "spelling is ambiguous. Each entry carries headword, " \
        "dictionary, license fields " \
        "(PRESERVE them when quoting), a short gloss, the entry body as structured plain " \
        "text (senses labeled; bounded at #{DEFINE_BODY_CAP} chars with an honest note — the " \
        "CLI `nabu define` is unbounded), and the entry's citations: where the cited work is " \
        "in the local catalog the citation carries a resolved passage urn (open it with " \
        "nabu_show); otherwise resolved_urn is null and the display text stands. A PRINT " \
        "citation of a reference work (a BDB page, a Wb volume/page/line, a Holder AcS " \
        "volume/column) may carry `scan`: " \
        "status (anchored/held/uncalibrated/out_of_range/not_held/unconfigured), urn (the " \
        "held scan's page passage or document — null when not held), leaf, pointer. Entries " \
        "may carry `crossrefs` — pointers to other entries, usually of the same dictionary, " \
        "sometimes of another (the Strong shelf's BDB ids) (kind, label verbatim, resolved_urn " \
        "of the target entry or null — open it with nabu_show). An entry whose dictionary " \
        "numbers its senses (LSJ, Lewis & Short) may carry `senses` — the attestations of ONE " \
        "sense: each sense holding a citation resolved to a held passage, or above one, in the " \
        "dictionary's order, with label (its numeral), path (\"VI.a\"), level, gloss (its opening " \
        "words) and its own held citations (capped; citations_more counts the rest). Bounded " \
        "(default #{DEFINE_DEFAULT_LIMIT} entries, max #{DEFINE_MAX_LIMIT}; homographs are " \
        "separate entries). Entries come in a declared rank order (config/define_ranking.yml): the " \
        "standard dictionary of the language first (LSJ, Lewis & Short, Bosworth-Toller…), common " \
        "nouns before proper names (`name: true` marks one), exact spellings before folded ones; " \
        "each dictionary's homographs are capped (pass `dictionary` to read one whole), and a " \
        "supplement entry rides in its main entry's `supplements`. `overview` lists EVERY dictionary " \
        "holding the headword with its short gloss and entry count — read it before the bodies. " \
        "`groups` is the same match grouped: the word as typed (match: exact) first, then each " \
        "similar word another rule reached (match: similar, `rule` says which — the Sanskrit and " \
        "Tibetan form tables, the Latin variants — each table answers for its own language only); " \
        "inside each its languages (label fields, `urns` of every entry), " \
        "inside each language its senses — glosses equal or contained merged, each with the " \
        "dictionaries giving it and the headword matched (romanized when held; `matched` says how a " \
        "row reached by a romanization or another spelling was found); a sense from_body " \
        "quotes the entry's opening where it has no short gloss. `summary` counts it in words. A `limit` you give " \
        "bounds the groups as it bounds the entries (the first rows in rank order; `groups_more` counts the " \
        "rest — leave limit out to group them all). " \
        "The owner's own notes on an entry ride along in `notes` — " \
        "useful curatorial context. `stages` joins the word to the dictionaries of its earlier and " \
        "later stages (Old English cyning → Middle English king) by the etymologies and descendant " \
        "lists the shelf states, along the lect registry's line of descent.".freeze

      ROOT_SCHEMES = %w[buckwalter dmg arabic].freeze
      ROOT_KEYS_UNBUILT_NOTE = "the root keys are not built in this catalog yet — the next nabu rebuild " \
                               "or `bundle exec rake builders:refresh` projects them"

      MEANING_UNINDEXED_NOTE = "a meaning lookup across every language needs the meaning index, which is not " \
                               "built in this library yet (the next nabu rebuild builds it) — give lang to " \
                               "search one language's dictionaries"

      DEFINE_SCHEMA = {
        type: "object",
        properties: {
          lemma: { type: "string",
                   description: "Dictionary form to look up (e.g. λόγος, virtus). Required unless " \
                                "root or meaning is given." },
          lang: { type: "string",
                  description: "Dictionary language. The enum (when present) is the LIVE set " \
                               "of shelves this catalog holds — e.g. grc → LSJ, lat → Lewis & " \
                               "Short, ang → Bosworth-Toller (Old English), chu → Wiktionary " \
                               "(Old Church Slavonic), *-pro → the Wiktionary reconstruction " \
                               "shelves." },
          limit: { type: "integer", minimum: 1, maximum: DEFINE_MAX_LIMIT,
                   default: DEFINE_DEFAULT_LIMIT, description: "Maximum entries returned." },
          lect: { type: "string",
                  description: "Restrict to shelves whose (language, source) RESOLUTION is this " \
                               "lect id or a more specific one under it (nabu-lects " \
                               "module; dictionary grain — per-source overrides included, so " \
                               "derom's la-vul scopes under roa, never lat). Errors if the " \
                               "module is not synced on this box." },
          dictionary: { type: "string",
                        description: "Restrict to one dictionary (its slug, as in the entry urns: lsj, " \
                                     "lewis-short, jastrow — case, punctuation and common names like " \
                                     "L&S or Monier-Williams resolve) or every dictionary of one source " \
                                     "(its source slug, e.g. lexica); lifts the per-dictionary homograph cap." },
          facets: { type: "object", additionalProperties: { type: "string" },
                    description: "Entry facet filters, an object of facet name → pattern, all " \
                                 "required (AND) — the categorical labels dictionaries attach " \
                                 "per entry: JMdict's domain / usage / dialect / loan_source, " \
                                 "WOLD's semantic_field / word_class / borrowed_status, TLS's " \
                                 "concept. {\"domain\": \"Buddhism\"} keeps only Buddhist-domain " \
                                 "senses. The pattern matches the value or its ref " \
                                 "case-insensitively; LIKE % patterns pass through. At most " \
                                 "#{MAX_FACET_FILTERS} pairs; untagged entries fall out." },
          root: { type: "string",
                  description: "INSTEAD of lemma: a consonantal Arabic root — Arabic script (رحم), " \
                               "Buckwalter as the Quranic Arabic Corpus writes it (rHm, Amn) or DMG " \
                               "as Corpus Coranicum writes it (rḥm, ʾmn) — returning the entries " \
                               "Lane's Lexicon files under it, with the root's Arabic form, the " \
                               "heading(s) hit, the total, and the tier that answered (strict; " \
                               "loose = weak radicals/reduplication folded, may over-merge; null = " \
                               "miss). The CLI twin is `nabu define --root`." },
          scheme: { type: "string", enum: ROOT_SCHEMES,
                    description: "With root: its notation (default: detected from its characters)." },
          meaning: { type: "string",
                     description: "INSTEAD of lemma: look up BY MEANING — a word of the dictionaries' " \
                                  "defining language (king, anger) returns the HEADWORDS whose short gloss " \
                                  "or leading senses carry it as a whole word, in three tiers: defined (the " \
                                  "first sense IS the word), sense (one listed sense), mention (inside a " \
                                  "sense); each with its language, gloss, entry urn and the dictionaries " \
                                  "reaching that tier, plus the dictionaries searched and matched. `lang` " \
                                  "narrows to one language's headwords (required until the meaning index " \
                                  "is built — the note says so); `limit` caps the headwords (default " \
                                  "#{DEFINE_MAX_LIMIT}). Open a headword with lemma + lang. The CLI twin is " \
                                  "`nabu define --meaning`." },
          attest: { type: "boolean",
                    description: "With lemma: each entry also carries `attestations` — every sense the dictionary " \
                                 "numbers with the count of its own citations, how many reach a held passage, the " \
                                 "earliest of those with its date, and the first passages oldest first with a " \
                                 "snippet; then the entry's coverage (citations, resolved, and the unresolved by " \
                                 "reason: work not held, reference not parsed, passage not in the held edition). " \
                                 "A dictionary that attaches no citation to a sense gives one list under the " \
                                 "entry, said so in `note`. The CLI twin is `nabu define --senses`." },
          include_restricted: INCLUDE_RESTRICTED_SCHEMA
        },
        additionalProperties: false
      }.freeze

      private

      def define(args)
        lemma = string_arg(args, "lemma")
        root = string_arg(args, "root")
        meaning = string_arg(args, "meaning")
        if [lemma, root, meaning].compact.size > 1
          raise InvalidArguments, "nabu_define takes one of lemma, root or meaning"
        end
        raise InvalidArguments, "nabu_define needs a lemma (or a root, or a meaning)" unless lemma || root || meaning

        lang = string_arg(args, "lang")
        catalog = resolve(@catalog) or return note(NO_CORPUS_NOTE)
        return note(NO_SHELF_NOTE) unless catalog.table_exists?(:dictionary_entries)
        return define_root(catalog, root, args) if root

        if lang && (langs = define_langs).any? && !langs.include?(lang)
          # A language served by a dictionary filed under another code
          # (config/dictionary_pointers.yml) is pointed to it.
          pointer = Nabu::Query::DictionaryPointers.default.line(catalog, lang, open_with: "dictionary=")
          raise InvalidArguments, pointer if pointer

          raise InvalidArguments, "lang must be one of #{langs.join(', ')} " \
                                  "(the dictionary shelves this catalog holds)"
        end
        return define_meaning(catalog, meaning, lang, args) if meaning

        limit = clamp(args["limit"], default: DEFINE_DEFAULT_LIMIT, max: DEFINE_MAX_LIMIT)
        include_restricted = args["include_restricted"] == true
        # P59-3: the shelf-grain lect scope, module pre-checked HERE (the
        # search_lect stance) so an absent module is a clean InvalidArguments.
        lect = string_arg(args, "lect")
        lects = nil
        if lect
          lects = lects_seam
          raise InvalidArguments, "lect needs the nabu-lects module — nabu-lects module not synced" unless lects
        end
        dictionary = define_dictionary_scope(catalog, string_arg(args, "dictionary"))
        ranking = Query::DefineRanking.default
        lookup = Query::Define.new(catalog: catalog, fulltext: resolve(@fulltext), lects: lects || :auto,
                                   scan_anchors: @scan_anchors, ranking: ranking)
                              .lookup(lemma, lang: lang, limit: limit, lect: lect, facets: facets_arg(args),
                                             dictionary: dictionary,
                                             per_dictionary: dictionary ? nil : ranking.homograph_cap,
                                             exclude_license: include_restricted ? [] : EXCLUDED_LICENSE_CLASSES)
        stages = dictionary ? [] : define_stages(catalog, lookup.entries, include_restricted: include_restricted)
        render_define_lookup(lookup, lemma: lemma, limit: limit, catalog: catalog, stages: stages,
                                     group_limit: args.key?("limit") ? limit : nil,
                                     attest: args["attest"] == true)
      end

      # The same word in its other stages (Query::WordStages), the card's
      # per-stage cap, the restricted classes left out like the entries.
      def define_stages(catalog, entries, include_restricted:)
        return [] if entries.empty?

        Query::WordStages.new(catalog: catalog, lects: lects_seam,
                              exclude_license: include_restricted ? [] : EXCLUDED_LICENSE_CLASSES)
                         .for_urns(entries.reject(&:kin).map(&:urn))
      end

      # The `dictionary` argument as the slug the shelf files it under —
      # the names readers use (LSJ, L&S, Monier-Williams) resolve; an
      # unknown one is refused naming its three nearest.
      def define_dictionary_scope(catalog, name)
        return nil unless name

        Query::ShelfNames.new(catalog: catalog).scope_slug!(name)
      rescue ValidationError => e
        raise InvalidArguments, "nabu_define: #{e.message}"
      end

      # The root lookup (Query::Define#by_root): the link's facts, then the
      # reached entries bounded like any define answer.
      def define_root(catalog, root, args)
        scheme = string_arg(args, "scheme")
        if scheme && !ROOT_SCHEMES.include?(scheme)
          raise InvalidArguments, "scheme must be one of #{ROOT_SCHEMES.join(', ')}"
        end
        return note(ROOT_KEYS_UNBUILT_NOTE) unless Query::RootLink.new(catalog: catalog).built?

        limit = clamp(args["limit"], default: DEFINE_DEFAULT_LIMIT, max: DEFINE_MAX_LIMIT)
        link, results = Query::Define.new(catalog: catalog, lila: nil, scan_anchors: @scan_anchors)
                                     .by_root(root, scheme: scheme&.to_sym, limit: limit)
        unless args["include_restricted"] == true
          results = results.reject { |r| EXCLUDED_LICENSE_CLASSES.include?(r.license_class) }
        end
        json(root: link.root, scheme: link.scheme.to_s, arabic: link.arabic, tier: link.tier&.to_s,
             headings: link.headings, total: link.total,
             entries: with_entry_labels(catalog,
                                        results.map { |result| attach_notes(catalog, result, define_payload(result)) }),
             note: root_note(link, results.size))
      end

      # Lookup by meaning (Query::MeaningLookup, the CLI's define
      # --meaning): headwords, not entry bodies — restricted sources'
      # dictionaries leave the scope unless include_restricted. A refusal
      # (no lang before the index is built; a word too common) is a note.
      def define_meaning(catalog, word, lang, args)
        limit = clamp(args["limit"], default: DEFINE_MAX_LIMIT, max: DEFINE_MAX_LIMIT)
        excluded = args["include_restricted"] == true ? [] : EXCLUDED_LICENSE_CLASSES
        lookup = Query::MeaningLookup.new(catalog: catalog, fulltext: resolve(@fulltext))
        return note(MEANING_UNINDEXED_NOTE) if lang.nil? && !lookup.indexed?

        result = lookup.run(word, lang: lang, exclude_license: excluded, listed: limit)
        json(meaning: result.word, lang: result.language,
             headwords: result.headwords.first(limit).map do |headword|
               meaning_payload(headword, result.listing(headword))
             end,
             total: result.headwords.size,
             searched: result.searched.size,
             matched: result.searched.select { |_, _, matched| matched.positive? }.map do |slug, language, matched|
               { dictionary: slug, language: language, entries: matched }
             end,
             not_indexed: result.unindexed,
             note: meaning_note(result, limit))
      rescue Query::MeaningLookup::Error => e
        note(e.message)
      end

      # +listing+ adds the written forms and the attestation count where
      # the glossaries give them (a lexical-list rarity reads as one).
      def meaning_payload(headword, listing = nil)
        row = { headword: headword.headword, language: headword.language, tier: headword.tier.to_s,
                gloss: headword.gloss, urn: headword.urn, dictionaries: headword.dictionaries }
        row[:written] = listing.written if listing && !listing.written.empty?
        row[:attestations] = listing.attestations if listing&.attestations
        row
      end

      def meaning_note(result, limit)
        total = result.headwords.size
        return "no headword is defined with ‘#{result.word}’ (gloss and leading senses, whole word)" if total.zero?

        shown = [total, limit].min
        note = "#{shown} of #{total} headwords, defined first"
        note += " — raise limit (max #{DEFINE_MAX_LIMIT}) or narrow with lang" if shown < total
        note
      end

      def root_note(link, shown)
        return "not a consonantal root in the #{link.scheme} notation — no lookup" if link.arabic.nil?
        return "no dictionary heading carries this root" unless link.hit?
        return "#{shown} of #{link.total} entries — raise limit (max #{DEFINE_MAX_LIMIT})" if shown < link.total

        "#{shown} #{shown == 1 ? 'entry' : 'entries'}"
      end

      # -- define internals ---------------------------------------------------------

      # The dictionary languages this catalog actually holds, live-derived at
      # serve time (P35-6 L4; the P11 hardcoded-list lesson): a newly synced
      # shelf language is advertised and accepted with zero code change. []
      # when the catalog (or its shelf table) is unavailable — the degrade
      # path: no enum is advertised and no lang is rejected, rather than
      # validating against a stale frozen list.
      # Split note: also read by #input_schema (tools.rb, tools/list); kept with its primary user.
      def define_langs
        catalog = resolve(@catalog)
        return [] unless catalog&.table_exists?(:dictionaries)

        # P106-3: the dictionary_stats census when derived (the desk-
        # commands law), the live distinct scan as the underived fallback.
        if catalog.table_exists?(:dictionary_stats) && !catalog[:dictionary_stats].empty?
          return catalog[:dictionary_stats].distinct.order(:language).select_map(:language)
        end

        catalog[:dictionaries].distinct.order(:language).select_map(:language)
      end

      # The miss answer; a Greek word the Greek lemma bank (LiGre) knows
      # carries the bank's records (form, part of speech, gender, address)
      # and says so in the note.
      def define_miss_payload(lookup, lemma)
        return { entries: [], note: define_miss_note(lemma) } if lookup.lemma_bank.empty?

        lines = lookup.lemma_bank.map { |record| Query::Define.lemma_bank_line(record) }
        { entries: [], note: "#{define_miss_note(lemma)}; the Greek lemma bank (LiGre) holds it: #{lines.join('; ')}",
          lemma_bank: lookup.lemma_bank.map do |record|
            { form: record.form, pos: record.pos, gender: record.gender, ligre_id: record.ligre_id }
          end }
      end

      def define_miss_note(lemma)
        # The slot resolves per call like every other reader here — the raw
        # @catalog may be a lazy opener Proc, and a miss once crashed on it.
        catalog = resolve(@catalog)
        langs = catalog[:dictionaries].distinct.order(:language).select_map(:language)
        "no dictionary entry for #{lemma.inspect} — the shelf holds " \
          "#{catalog[:dictionaries].count} dictionaries (#{langs.join(', ')}); " \
          "diacritics are optional; the lemma must be a dictionary form " \
          "(a search by lemma finds attestations)"
      end

      # A ranked lookup (Query::Define#lookup): the overview of every
      # dictionary holding the headword, the entries in rank order, and a
      # note naming what the caps held back. Each served entry carries its
      # owner notes (P24-1) — the note lane on the dictionary surface.
      # +group_limit+ is the limit the caller gave (nil when none): it bounds
      # the groups as it bounds the entries, the rest counted in groups_more.
      def render_define_lookup(lookup, lemma:, limit:, catalog:, stages: [], group_limit: nil, attest: false)
        return json(define_miss_payload(lookup, lemma)) if lookup.entries.empty?

        # The attestations of every entry, read for the whole answer at once.
        reports = attest ? define_attestations(catalog, lookup.entries) : {}

        # Each overview row and entry carries its labels (tools/labels.rb):
        # the shelf's own lect where it has one, else the entry's language.
        payload = {
          overview: with_entry_labels(catalog, lookup.overview.map do |line|
            row = { dictionary: line.dictionary_slug, dictionary_title: line.dictionary_title,
                    language: line.language, headword: line.headword, gloss: line.gloss, entries: line.entries,
                    names: line.names }
            # No short gloss in that dictionary: its leading entry's opening
            # words stand, flagged.
            line.gloss_from ? row.merge(gloss_from: line.gloss_from) : row
          end),
          entries: with_entry_labels(catalog, lookup.entries.map do |result|
            attach_notes(catalog, result, define_payload(result, attest: reports[result.urn]))
          end),
          total: lookup.total,
          note: define_lookup_note(lookup, limit)
        }
        payload[:stages] = stages.map { |stage| stage_payload(stage) } unless stages.empty?
        groups = Query::DefineGroups.new(labels: record_labels(catalog)).build(lookup, limit: group_limit)
        payload[:groups] = groups.words.map { |word| define_word_payload(word) }
        payload[:summary] = groups.summary
        payload[:groups_more] = groups.hidden if groups.hidden.positive?
        json(payload)
      end

      # One word of the grouped overview (Query::DefineGroups): your word
      # or a similar one with the rule that reached it, its languages, each
      # language's senses (capped at DEFINE_MAX_SENSES, the rest counted)
      # and the entry addresses that open the language's full entries.
      def define_word_payload(word)
        base = { word: word.headword, key: word.key, match: word.match }
        base[:rule] = word.rule if word.rule
        base.merge(entries: word.entries, dictionaries: word.dictionaries,
                   languages: word.languages.map { |language| define_language_payload(language) })
      end

      def define_language_payload(language)
        base = { language: language.language, lect: language.lect, language_name: language.language_name,
                 lect_name: language.lect_name, family: language.family, branch: language.branch }.compact
        senses = language.senses.first(DEFINE_MAX_SENSES).map { |sense| define_sense_payload(sense) }
        base = base.merge(look_alike: language.look_alike, entries: language.entries,
                          dictionaries: language.dictionaries, urns: language.urns, senses: senses)
        base[:kin] = language.kin if language.kin
        more = language.senses.size - senses.size
        more.positive? ? base.merge(senses_more: more) : base
      end

      def define_sense_payload(sense)
        { gloss: sense.gloss, from_body: sense.from_body, sense_record: sense.sense_record,
          headwords: sense.headwords.map do |h|
            { headword: h.headword, romanized: h.romanized, matched: h.matched }.compact
          end,
          dictionaries: sense.dictionaries, cited_by: sense.cited_by }
      end

      # A stage with no entries is a rung of the line the dictionaries name
      # but the shelf holds no entry for: entry_held false, and the
      # statement that names it (named_by).
      def stage_payload(stage)
        payload = { language: stage.language, direction: stage.direction.to_s, more: stage.more,
                    words: stage.words, spellings: stage.spellings,
                    entries: stage.entries.map do |entry|
                      { urn: entry.urn, headword: entry.headword, dictionary: entry.dictionary_slug,
                        license_class: entry.license_class, gloss: entry.gloss, word: entry.word,
                        joined_by: entry.basis,
                        from: { language: entry.from_language, word: entry.from_word } }
                        .tap { |row| drop_blank_gloss(row) }
                    end }
        return payload unless stage.entries.empty?

        payload.merge(entry_held: false,
                      named_by: { joined_by: stage.named_by[:basis],
                                  from: { language: stage.named_by[:language], word: stage.named_by[:word] } })
      end

      def define_lookup_note(lookup, limit)
        shown = lookup.entries.size
        return "#{shown} #{shown == 1 ? 'entry' : 'entries'}" if shown >= lookup.total

        capped = lookup.capped.map { |slug, n| "#{slug} +#{n}" }
        note = "#{shown} of #{lookup.total} entries"
        unless capped.empty?
          note += " — homographs capped per dictionary (#{capped.join(', ')}; pass dictionary to read one whole)"
        end
        note += " — raise limit (max #{DEFINE_MAX_LIMIT})" if shown >= limit && limit < DEFINE_MAX_LIMIT
        note
      end

      # Split note: also read by nabu_show and nabu_etym's fallback; kept with its primary user.
      # +attest+: the entry's Query::SenseAttestations::Report, when asked.
      def define_payload(result, attest: nil)
        body = result.body
        truncated = body.length > DEFINE_BODY_CAP
        base = {
          urn: result.urn, dictionary: result.dictionary_slug,
          dictionary_title: result.dictionary_title, headword: result.headword,
          language: result.language, license_class: result.license_class,
          license: result.license, source: result.source_slug, gloss: result.gloss,
          body: truncated ? "#{body[0, DEFINE_BODY_CAP]}…" : body,
          body_truncated: truncated,
          citations: define_citations(result)
        }
        drop_blank_gloss(base)
        base = base.merge(crossrefs: define_crossrefs(result)) unless result.crossrefs.empty?
        base = base.merge(name: true) if result.name
        # Reached through another script or spelling: the key that matched
        # (the headword stays the dictionary's own).
        base = base.merge(matched: result.matched) if result.matched
        # From a kin language's shelf (the nearest ancestor or a descendant
        # of the language asked for): whose shelf it is.
        base = base.merge(kin: result.kin) if result.kin
        base = base.merge(supplements: result.supplements.map { |extra| supplement_payload(extra) }) \
          unless result.supplements.empty?
        base = base.merge(reflex_fields(result.reflexes, cap: DEFINE_MAX_REFLEXES)) unless result.reflexes.empty?
        base = base.merge(define_senses(result))
        base = base.merge(attestations: attestation_payload(attest)) if attest
        return base unless truncated

        base.merge(note: "entry body truncated at #{DEFINE_BODY_CAP} chars — " \
                         "`nabu define #{result.headword}` (CLI) renders it whole")
      end

      # A supplement joined to its main entry (Toller's additions): urn,
      # gloss and the body under the same cap as any entry body.
      def supplement_payload(extra)
        truncated = extra.body.length > DEFINE_BODY_CAP
        drop_blank_gloss({ urn: extra.urn, gloss: extra.gloss,
                           body: truncated ? "#{extra.body[0, DEFINE_BODY_CAP]}…" : extra.body,
                           body_truncated: truncated })
      end

      # A short gloss is present only when held: absent, never null or blank.
      def drop_blank_gloss(row)
        row.delete(:gloss) if row[:gloss].to_s.strip.empty?
        row
      end

      # P123-1: cross-references, resolved first (actionable), capped.
      def define_crossrefs(result)
        ordered = result.crossrefs.partition(&:resolved_urn).flatten(1)
        ordered.first(DEFINE_MAX_CROSSREFS).map do |crossref|
          { kind: crossref.kind, label: crossref.label, resolved_urn: crossref.resolved_urn }
        end
      end

      # Resolved citations first (they are the actionable ones), capped. A
      # print citation a configured reference work claims carries its scan
      # anchor (present-only key): status, the show-able urn (nil unless
      # the scan is held), leaf, and the CLI card's pointer wording.
      def define_citations(result)
        ordered = result.citations.partition(&:resolved_urn).flatten(1)
        ordered.first(DEFINE_MAX_CITATIONS).map do |citation|
          base = { label: citation.label, resolved_urn: citation.resolved_urn }
          citation.scan ? base.merge(scan: scan_payload(citation.scan)) : base
        end
      end

      # The attestations of one sense: {senses: […]} for an entry whose
      # dictionary numbers its senses and whose citations resolve to held
      # passages (Query::Define.held_senses — the selection the command
      # line and the Dictionary page share), {} otherwise. Each sense:
      # its numeral (label), path, level, gloss and its own held citations,
      # capped, the rest counted in citations_more; senses_more counts the
      # senses beyond the cap.
      def define_senses(result)
        held = Nabu::Query::Define.held_senses(result)
        return {} if held.empty?

        rows = held.first(DEFINE_MAX_SENSE_ROWS).map do |sense, citations|
          row = { label: sense.label, path: sense.path, level: sense.level, gloss: sense.gloss,
                  citations: citations.first(DEFINE_SENSE_CITATIONS).map do |citation|
                    { label: citation.label, resolved_urn: citation.resolved_urn }
                  end }
          more = citations.size - DEFINE_SENSE_CITATIONS
          more.positive? ? row.merge(citations_more: more) : row
        end
        more = held.size - rows.size
        more.positive? ? { senses: rows, senses_more: more } : { senses: rows }
      end

      # { entry urn => Query::SenseAttestations::Report } for +results+,
      # snippets for the passages each sense carries.
      def define_attestations(catalog, results)
        Query::SenseAttestations.new(catalog: catalog).reports(results, shown: DEFINE_SENSE_CITATIONS)
      end

      # One entry's attestations (Query::SenseAttestations): its senses —
      # or its one flat list, said so in `note` — each with the count of
      # its citations and of those resolved, the earliest dated passage and
      # the first passages oldest first with snippets (the rest counted in
      # passages_more; senses beyond the cap in senses_more), then the
      # entry's coverage with the unresolved counted by reason.
      def attestation_payload(report)
        rows = report.groups.first(DEFINE_MAX_SENSE_ROWS).map { |group| attestation_group_payload(group) }
        payload = { sensed: report.sensed, senses: rows }
        payload[:senses_more] = report.groups.size - rows.size if report.groups.size > rows.size
        unless report.sensed
          payload[:note] = "this dictionary does not attach its citations to senses: they are listed under the entry"
        end
        payload.merge(coverage: { citations: report.total, resolved: report.resolved,
                                  unresolved: report.unresolved.to_h do |klass, count|
                                    [Query::SenseAttestations.miss_label(klass), count]
                                  end })
      end

      def attestation_group_payload(group)
        row = { label: group.label, path: group.path, level: group.level, gloss: group.gloss }.compact
        row = row.merge(cited: group.cited, resolved: group.resolved)
        row[:earliest] = attestation_passage(group.earliest, snippet: false) if group.earliest
        shown = group.attestations.first(DEFINE_SENSE_CITATIONS)
        row[:passages] = shown.map { |attestation| attestation_passage(attestation) } unless shown.empty?
        row[:passages_more] = group.attestations.size - shown.size if group.attestations.size > shown.size
        row
      end

      def attestation_passage(attestation, snippet: true)
        row = { label: attestation.label, urn: attestation.urn }
        if (date = attestation.date)
          row[:date] = date[:span]
          row[:date_basis] = date[:basis_label] unless date[:basis] == Query::DateBasis::COMPOSITION
        end
        row[:snippet] = attestation.snippet if snippet && attestation.snippet
        row
      end

      def scan_payload(anchor)
        { status: anchor.status.to_s, work: anchor.work, volume: anchor.volume, page: anchor.page,
          column: anchor.column, line: anchor.line, leaf: anchor.leaf, item: anchor.item, urn: anchor.urn,
          pointer: anchor.pointer }
      end
    end
  end
end
