# frozen_string_literal: true

# Nabu::MCP::Tools — the nabu_concord tool. A partial of
# lib/nabu/mcp/tools.rb, the registry that loads it.
module Nabu
  module MCP
    class Tools
      CONCORD_DESCRIPTION =
        "Concordance (KWIC — keyword-in-context) over the local nabu corpus: one row per hit as " \
        "left context / matched keyword / right context, the keyword located in the PRISTINE " \
        "edition text (accents intact). Give EXACTLY ONE of `query` (full-text, same syntax as " \
        "nabu_search: words AND, \"phrase\", prefix*, diacritics optional — a phrase, or words " \
        "standing together, fill the keyword) or `lemma` (exact dictionary form over the " \
        "treebanks — the keyword is the inflected form). Rows come in CORPUS order " \
        "(urn/citation) unless `sort` names a position (left1/left2/right1/right2 — the " \
        "first/second word before/after the keyword; date; source). `total` counts the " \
        "matching passages; `total_bounded: true` means it is a FLOOR (the concordance reads " \
        "up to #{Query::Concord::POOL_CEILING} matches in corpus order) — never report a bounded total as " \
        "the count. `sample` draws that many rows at random (`seed` repeats a draw; the payload " \
        "names the seed used). `format` (csv|jsonl) adds the rows serialized under `export`. " \
        "Every payload carries a `manifest` (query, filters, library state, total, date) for " \
        "citing the concordance. Filters as nabu_search: lang, license, source, axis, from/to/" \
        "century, date_basis, place, script, kind, facets, lect, loans — with query and lemma alike " \
        "(on a lemma, as on nabu_search's lemma lane). Context is trimmed to `width` characters per side (default " \
        "#{CONCORD_DEFAULT_WIDTH}, max #{CONCORD_MAX_WIDTH}; … marks clipped context). Bounded " \
        "(default #{CONCORD_DEFAULT_LIMIT}, max #{CONCORD_MAX_LIMIT}) with an honest 'showing k' " \
        "note; `offset` pages through the lines in their order (within the matches read). Each row " \
        "carries urn, language, license_class, source and its document's `date` (span, basis, " \
        "century, as nabu_search's hits) — PRESERVE the license fields when quoting. `counts` " \
        "tallies the matches read by language, century and source. Use nabu_show for a hit's full " \
        "passage, nabu_search when you want ranked relevance rather than a scan.".freeze

      # The document filters nabu_concord shares with nabu_search — the
      # same argument schema, the same resolution helpers and refusals.
      CONCORD_FILTER_ARGS = %i[source axis tier quality min_quality from to century date_basis place script kind facets
                               lect loans].freeze

      # The filters the per-century view composes with (Query::Century).
      BY_CENTURY_FILTERS = %w[lang license from to century place].freeze
      # The concordance-by-sense composition set (the CLI's SENSE_CONCORD_OPTIONS).
      # const: an argument vocabulary mirroring the CLI flags, not a corpus claim
      CONCORD_SENSE_ARGS = %w[sense lemma source limit offset width include_restricted].freeze

      BY_CENTURY_RATE_NOTES = {
        unbuilt: "no rate per million: the word counts per century are not built in this library yet",
        earlier: "no rate per million: the word counts per century were made under the earlier dating rule " \
                 "(every range in its earliest century) and are counted again with the next refresh",
        phrase: "no rate per million: it is given for one word or one prefix (word*), not a phrase",
        place: "no rate per million under a place filter: the words are not counted by place"
      }.freeze

      CONCORD_SCHEMA = {
        type: "object",
        properties: {
          query: { type: "string",
                   description: "Full-text query. Mutually exclusive with lemma." },
          lemma: { type: "string",
                   description: "Dictionary form for exact-lemma treebank concordance. " \
                                "Mutually exclusive with query." },
          lang: { type: "string",
                  description: LANG_STAGE_DESCRIPTION },
          license: { type: "string", enum: LICENSE_CLASSES,
                     description: "Exact effective license class filter." },
          **SEARCH_SCHEMA.fetch(:properties).slice(*CONCORD_FILTER_ARGS),
          sort: { type: "string", enum: Query::Concord::SORTS + Query::Concord::SORT_ALIASES.keys,
                  description: "Row order (default corpus order): left1/left2 — the first/second " \
                               "word before the keyword; right1/right2 — after it (left/right = " \
                               "left1/right1); date — the document's primary date, earliest first, " \
                               "undated last; source — by source slug. Words compare case- and " \
                               "accent-blind." },
          sample: { type: "integer", minimum: 1, maximum: CONCORD_MAX_LIMIT,
                    description: "Draw this many rows at random from the matches read (replaces limit)." },
          seed: { type: "integer", minimum: 0,
                  description: "The sample's seed: the same seed over the same library gives the same rows." },
          format: { type: "string", enum: Query::ConcordExport::FORMATS,
                    description: "Also serialize the rows (csv or jsonl) under `export`, beside the manifest." },
          limit: { type: "integer", minimum: 1, maximum: CONCORD_MAX_LIMIT,
                   default: CONCORD_DEFAULT_LIMIT, description: "Maximum KWIC rows returned." },
          offset: { type: "integer", minimum: 0, default: 0,
                    description: "Skip this many lines first (in the page's order): the next page " \
                                 "of lines, within the matches read. Not with sample." },
          width: { type: "integer", minimum: 1, maximum: CONCORD_MAX_WIDTH,
                   default: CONCORD_DEFAULT_WIDTH,
                   description: "Context characters per side (left and right)." },
          include_restricted: INCLUDE_RESTRICTED_SCHEMA,
          fold: SEARCH_SCHEMA.dig(:properties, :fold),
          sense: { type: "string",
                   description: "Concordance by word sense instead of a query: the lines whose token cites this " \
                                "sense (a DCS WordSem id or a sense name, as the sense lane of nabu_search); with " \
                                "lemma, that word's tokens in the sense. Composes with lemma, source, limit, " \
                                "offset and width." },
          by_century: { type: "boolean",
                        description: "Also return `by_century`: the dated documents attesting the query " \
                                     "per century, and — for one word or one prefix (στρατηγ*) — the " \
                                     "matching words and their rate per million words of the dated " \
                                     "documents of that century in the same language (and licence). " \
                                     "Every match counts, not only the lines read. A text query only; " \
                                     "composes with lang, license, from/to/century and place." }
        },
        additionalProperties: false
      }.freeze

      private

      def concord(args)
        return sense_concord(args) unless args["sense"].nil?

        term, mode = search_term(args)
        license = license_arg(args)
        include_restricted = args["include_restricted"] == true
        if license && EXCLUDED_LICENSE_CLASSES.include?(license) && !include_restricted
          return note("license class #{license} is excluded by default from this surface " \
                      "(it must never leak casually); pass include_restricted: true to " \
                      "concord it deliberately")
        end

        sort, sample, seed, format = concord_shape(args)
        filters, lects = concord_filters(args)
        catalog = resolve(@catalog) or return note(NO_CORPUS_NOTE)
        source, sources = search_scope(args, catalog)
        filters = filters.merge(source: source, sources: sources)
        fulltext = search_index(mode) or return note(mode == :lemma ? LEMMA_REBUILDING_NOTE : REBUILDING_NOTE)

        limit = clamp(args["limit"], default: CONCORD_DEFAULT_LIMIT, max: CONCORD_MAX_LIMIT)
        width = clamp(args["width"], default: CONCORD_DEFAULT_WIDTH, max: CONCORD_MAX_WIDTH)
        offset = concord_offset(args, sample)
        concordance = Query::Concord.new(catalog: catalog, fulltext: fulltext, lects: lects || :auto)
        tier = lane_tier_scope(args, source, catalog)
        concordance.tier_scope = tier
        page = concordance.page(
          mode == :lemma ? nil : term, lemma: mode == :lemma ? term : nil,
                                       lang: args["lang"], license: license, limit: offset + limit + 1,
                                       width: width, filters: filters, sort: sort, sample: sample, seed: seed,
                                       hold_out: include_restricted ? [] : EXCLUDED_LICENSE_CLASSES, counts: true,
                                       fold: args["fold"] == true
        )
        request = { query: (term if mode == :text), lemma: (term if mode == :lemma), sample: sample, width: width,
                    filters: { lang: args["lang"], license: license }.merge(filters) }
        left_out = window_left_out(catalog, filters.merge(lang: args["lang"], license: license, lects: lects),
                                   include_restricted: include_restricted)
        by_century = concord_by_century(args, term, mode, catalog: catalog, fulltext: fulltext, license: license,
                                                          tier: tier)
        record = lane_tier_record(tier, catalog, short: page.rows.size <= offset + limit, source: source,
                                                 note: concordance.tier_note) do |other|
          concord_other_tier?(other, term, mode, catalog: catalog, fulltext: fulltext, lang: args["lang"],
                                                 license: license)
        end
        render_concord(page, limit: sample || limit, offset: offset, width: width, catalog: catalog,
                             request: request, format: format, left_out: left_out, by_century: by_century,
                             tier: record)
      rescue Nabu::Error => e
        raise InvalidArguments, e.message
      end

      # -- concord internals -------------------------------------------------------

      # [sort, sample, seed, format], validated.
      # The concordance by sense (the CLI's concord --sense,
      # Query::SenseConcord): the lines whose token cites one dictionary
      # sense, read from the sense index alone. Held-out licence classes
      # are dropped from the page unless include_restricted.
      def sense_concord(args)
        lane_conflicts!(args, "sense", CONCORD_SENSE_ARGS)
        return note(NO_FACET_MAP_NOTE) unless @facet_map

        term = string_arg(args, "sense") or raise InvalidArguments, "sense names a sense id or a sense name"
        catalog = resolve(@catalog) or return note(NO_CORPUS_NOTE)
        source = string_arg(args, "source")
        Query::SourceScope.validate_source!(catalog, source)
        limit = clamp(args["limit"], default: CONCORD_DEFAULT_LIMIT, max: CONCORD_MAX_LIMIT)
        width = clamp(args["width"], default: CONCORD_DEFAULT_WIDTH, max: CONCORD_MAX_WIDTH)
        offset = concord_offset(args, nil)
        page = Query::SenseConcord.new(catalog: catalog, facet_map: @facet_map)
                                  .page(term, lemma: string_arg(args, "lemma"), source: source, limit: limit,
                                              offset: offset, width: width)
        json(sense_concord_payload(page, args["include_restricted"] == true, offset))
      rescue Query::Senses::Error, Query::SourceScope::Error => e
        raise InvalidArguments, e.message
      end

      def sense_concord_payload(page, include_restricted, offset)
        lines = page.lines.reject { |line| !include_restricted && withhold?(line.row.license_class, false) }
        withheld = page.lines.size - lines.size
        payload = {
          type: "sense_concordance", query: page.query, lemma: page.lemma,
          senses: page.senses.map { |sense| { id: sense.id, headword: sense.headword, gloss: sense.gloss }.compact },
          total: page.total, total_bounded: page.bounded, offset: offset,
          rows: lines.map do |line|
            row = line.row
            { urn: row.urn, language: row.language, license_class: row.license_class, source: row.source,
              left: row.left, keyword: row.keyword, right: row.right, lemma: line.lemma, located: row.located }
          end
        }.compact
        payload[:withheld] = withheld if withheld.positive?
        payload[:others] = page.others.first(8).to_h unless page.others.empty?
        read = "; the first #{page.read} of the sense's #{page.passages} passages read" if page.bounded
        payload[:note] = if page.senses.empty?
                           "no sense matches #{page.query.inspect} in the sense index (an id, or a sense name)"
                         else
                           "the keyword is the token citing the sense; corpus order#{read}"
                         end
        payload
      end

      def concord_shape(args)
        sort = Query::Concord.sort_name(string_arg(args, "sort"))
        sample = int_arg(args, "sample")
        seed = int_arg(args, "seed")
        if sample && !sample.between?(1, CONCORD_MAX_LIMIT)
          raise InvalidArguments, "sample draws 1 to #{CONCORD_MAX_LIMIT} rows"
        end
        raise InvalidArguments, "seed repeats a sample — give sample with it" if seed && sample.nil?
        raise InvalidArguments, "seed is a whole number of 0 or more" if seed&.negative?

        format = string_arg(args, "format")
        if format && !Query::ConcordExport::FORMATS.include?(format)
          raise InvalidArguments,
                "unknown format #{format.inspect} (choose from #{Query::ConcordExport::FORMATS.join(', ')})"
        end

        [sort, sample, seed, format]
      rescue Nabu::Error => e
        raise InvalidArguments, e.message
      end

      # The lines skipped before the page (0 = the first page); refused
      # with a sample, which is drawn whole.
      def concord_offset(args, sample)
        offset = int_arg(args, "offset") || 0
        raise InvalidArguments, "offset is a whole number of 0 or more" if offset.negative?
        if offset.positive? && sample
          raise InvalidArguments, "offset pages the lines in order — a sample is drawn whole"
        end

        offset
      end

      # [filters (Concord's keys, source/axis added by the caller), lects]
      # through nabu_search's own resolution helpers and refusals; every
      # one composes with query and lemma alike (Query::Concord::LEMMA_FILTERS).
      def concord_filters(args)
        from, to, place = search_date(args)
        kind = search_kind(args)
        facets = (search_facets(args) || {}).merge(kind ? { "kind" => kind } : {})
        lect, lects = search_lect(args)
        filters = { from: from, to: to, place: place, date_basis: search_date_basis(args),
                    script: search_script(args), facets: (facets unless facets.empty?), lect: lect,
                    loans: string_arg(args, "loans") }
        [filters, lects]
      end

      # Does +other+ (a tier scope) hold a line for the term? One capped
      # count, or a one-hit lemma read.
      def concord_other_tier?(other, term, mode, catalog:, fulltext:, lang:, license:)
        if mode == :lemma
          probe = Query::LemmaSearch.new(catalog: catalog, fulltext: fulltext)
          probe.tier_scope = other
          return probe.run(term, limit: 1, lang: lang, license: license).any?
        end

        probe = Query::Search.new(catalog: catalog, fulltext: fulltext)
        probe.tier_scope = other
        probe.count(term, lang: lang, license: license, cap: 1).positive?
      end

      def render_concord(page, limit:, width:, catalog:, request:, format:, offset: 0, left_out: nil,
                         by_century: nil, tier: nil)
        manifest = concord_manifest(page, request, catalog: catalog, format: format)
        if page.rows.empty?
          empty = with_tier({ rows: [], total: page.total, total_bounded: page.bounded, note: "no matches",
                              coverage: coverage_hint(catalog), manifest: manifest }, tier)
          empty[:by_century] = by_century if by_century
          concord_withheld(empty, page)
          empty[:stage] = { lect: page.stage.lect, name: page.stage.name } if page.stage
          return json(with_left_out(empty, left_out))
        end

        shown = page.rows.drop(offset).first(limit)
        sources = sources_by_urn(catalog, shown.map(&:urn))
        # The lines' label facts in one keyed read set (the search hit's
        # labels: date, names, family, lect, kind, place).
        labels = record_labels(catalog)
        facts = labels.passages(shown.map(&:urn))
        payload = with_tier({ width: width, total: page.total, total_bounded: page.bounded,
                              rows: shown.map { |row| concord_row_payload(row, sources, labels, facts) },
                              note: concord_note(page, shown, limit, offset),
                              counts: concord_counts(page) }, tier)
        unlocated = shown.count { |row| !row.located }
        if unlocated.positive?
          payload[:unlocated] = unlocated
          payload[:unlocated_note] = "#{unlocated} #{unlocated == 1 ? 'match whose word' : 'matches whose word'} " \
                                     "could not be shown in context — read #{unlocated == 1 ? 'it' : 'them'} whole"
        end
        concord_withheld(payload, page)
        payload[:stage] = { lect: page.stage.lect, name: page.stage.name } if page.stage
        payload[:offset] = offset if offset.positive?
        payload[:sort] = page.sort if page.sort
        payload[:seed] = page.seed if page.seed
        payload[:notes] = page.notes unless page.notes.empty?
        payload[:export] = Query::ConcordExport.serialize(shown, format) if format
        payload[:by_century] = by_century if by_century
        json(with_left_out(payload, left_out).merge(manifest: manifest))
      end

      # The matches the restricted licence classes leave out of the lines
      # and the total (Page#withheld), and why — so a reader comparing
      # this count with an unrestricted one sees the difference named.
      def concord_withheld(payload, page)
        return if page.withheld.nil? || page.withheld.zero?

        floor = "at least " if page.bounded
        one = page.withheld == 1
        payload[:withheld] = page.withheld
        payload[:withheld_note] = "#{floor}#{page.withheld} more #{one ? 'match is' : 'matches are'} not " \
                                  "shown here: #{one ? 'it lies' : 'they lie'} in texts whose licence " \
                                  "keeps them to private research or forbids passing them on, which this view " \
                                  "leaves out; the command line on this machine shows them"
      end

      def concord_note(page, shown, limit, offset = 0)
        total = "#{'at least ' if page.bounded}#{page.total} matching passages"
        line = if page.seed
                 "#{shown.size} rows sampled (seed #{page.seed}) of #{total}"
               elsif offset.positive?
                 span = shown.empty? ? "none past line #{offset}" : "#{offset + 1}–#{offset + shown.size}"
                 "rows #{span} of #{total}#{'; more follow' if page.rows.size > offset + limit}"
               elsif page.rows.size > limit
                 "more than #{limit} rows, showing #{limit} of #{total} — raise limit " \
                   "(max #{CONCORD_MAX_LIMIT}), sort, sample or refine"
               else
                 "#{shown.size} rows, showing #{shown.size} of #{total}"
               end
        return line if page.complete || page.cut

        "#{line} — the rows come from the first #{page.read} matches in corpus order" \
          "#{'; the total is a bounded count, a floor' if page.bounded}"
      end

      # The manifest (Query::ConcordExport) minus the per-file keys: what
      # was asked, the library state, the total and the date.
      def concord_manifest(page, request, catalog:, format:)
        ledger = resolve(@ledger)
        state = Nabu::Ops::LibraryState.current(catalog: catalog, ledger: ledger) if ledger
        Query::ConcordExport.manifest(page: page, request: request, library_state: state, format: format)
                            .except("rows", "file", "columns", "licences", "sources", "notes", "width")
      rescue Sequel::DatabaseError
        Query::ConcordExport.manifest(page: page, request: request, library_state: nil, format: format)
                            .except("rows", "file", "columns", "licences", "sources", "notes", "width")
      end

      # The matches read, tallied (Query::Concord#tally): `over` how many,
      # `complete` whether they are every match; language and source by
      # count, most first; centuries in time order, the undated (nil) last.
      def concord_counts(page)
        counts = page.counts or return nil
        # centuries in time order, then the lines of documents placed in no
        # century (Store::CenturyPlacement::UNPLACED), then the undated
        last = Store::CenturyPlacement::UNPLACED
        rank = { nil => 2, last => 1 }
        order = ->(index) { [rank.fetch(index, 0), index || 0] }
        centuries = counts[:century].sort_by { |index, _n| order.call(index) }.map do |index, n|
          { century: Query::DateBasis.placed_label(index), passages: n }
        end
        { over: counts[:over], complete: page.complete, language: concord_by_count(counts[:language], :language),
          century: centuries, source: concord_by_count(counts[:source], :source) }
      end

      def concord_by_count(hash, key)
        hash.sort_by { |value, n| [-n, value.to_s] }.map { |value, n| { key => value, passages: n } }
      end

      # Left/keyword/right are already width-trimmed by Concord; the model can
      # reassemble the KWIC line or read the keyword in isolation. license
      # fields ride on every row, per contract. tier (P26-4): present only on
      # NON-gold lemma-mode rows — the lemma-hit mirror (silver labeled, gold
      # and text-mode rows unlabeled as ever).
      def concord_row_payload(row, sources, labels = nil, facts = {})
        fact = facts.fetch(row.urn, {})
        payload = { urn: row.urn, language: row.language, license_class: row.license_class,
                    source: sources[row.urn], left: row.left, keyword: row.keyword, right: row.right,
                    date: fact[:date] || { span: nil, basis: nil, century: nil } }
        # lemma_tier (and `tier`, its old spelling, for one release).
        payload.merge!(lemma_tier: row.tier, tier: row.tier) if row.tier && row.tier != "gold"
        payload[:located] = false unless row.located
        labels ? payload.merge(hit_label_fields(labels, row.language, fact)) : payload
      end

      # -- by century (the per-million view) ---------------------------------

      # The `by_century` block, or nil when not asked. The command line's
      # diachrony (Query::Century): every dated document that attests the
      # query, and for one word or one prefix the matching words and the
      # rate per million words of the century.
      def concord_by_century(args, term, mode, catalog:, fulltext:, license:, tier: nil)
        return nil unless args["by_century"] == true
        if mode == :lemma
          raise InvalidArguments, "by_century counts the words of a text query — for a lemma, ask nabu_lemma"
        end

        given = (CONCORD_FILTER_ARGS.map(&:to_s) - BY_CENTURY_FILTERS - ["tier"]).reject { |key| args[key].nil? }
        unless given.empty?
          raise InvalidArguments, "by_century composes with lang, license, from/to/century and place, " \
                                  "not with #{given.join(', ')}"
        end

        from, to, place = search_date(args)
        result = Query::Century.new(catalog: catalog, fulltext: fulltext)
                               .run(query: term, lang: args["lang"], license: license, from: from, to: to,
                                    place: place, tier: tier)
        by_century_payload(result)
      end

      def by_century_payload(result)
        rated = result.rate == :given
        row = lambda do |bucket, key|
          cell = { key => bucket.label, documents: bucket.documents }
          next cell unless rated

          cell.merge(words: bucket.words, century_words: bucket.denominator,
                     per_million: bucket.per_million&.round(1))
        end
        block = { centuries: result.buckets.map { |bucket| row.call(bucket, :century) },
                  total_documents: result.total_documents,
                  multi_century: result.multi_century,
                  dated: "a document counts in the century of its earliest year, a range of two centuries " \
                         "in the first; undated documents are absent" }
        # not_placed: present when dated documents are counted in no
        # century (Store::CenturyPlacement) — kept out of `centuries`,
        # counted in total_documents.
        if (unplaced = result.unplaced)
          block[:not_placed] = row.call(unplaced, :row).merge(
            why: "a range over two centuries; a fragment collection, testimonia or doubtful work dated only " \
                 "by its author's era; or a document whose date is another text's"
          )
        end
        # reference_works_left_out: present when a language was given and
        # modern grammars, dictionaries or word lists about it, written in
        # another language, were left out (Query::ReferenceWorks).
        block[:reference_works_left_out] = result.reference_works if result.reference_works.positive?
        # year_zero_left_out: present when date rows naming year 0 (no such
        # year) left documents out.
        block[:year_zero_left_out] = result.year_zero if result.year_zero.positive?
        if rated
          block[:per_million] = "matching words (#{result.terms.join(', ')}; a repeat counted each time) ÷ every " \
                                "word of the dated documents of the same century, language and licence × " \
                                "1,000,000 — words as the full-text index counts them; null where a date " \
                                "window cuts the century"
        elsif result.rate
          block[:note] = BY_CENTURY_RATE_NOTES.fetch(result.rate)
        end
        block
      end
    end
  end
end
