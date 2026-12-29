# frozen_string_literal: true

require_relative "../../query/graded"
require_relative "../../query/sign_graded"
require_relative "../../query/char_search"
require_relative "../../query/gloss_line_search"
require_relative "../../query/sign_glyph"

# Nabu::MCP::Tools — the lanes of nabu_search that search by the SHAPE of
# the text rather than its words: by cuneiform sign (`sign`, the inverse
# of nabu_signs), by character set (`charset`, graded reading) and sign
# set (`signset`), by the structure of Han characters (`radical`,
# `strokes`, `char_component`), and by the token glosses upstream lays on
# the words (`gloss_lines`). Each is the command line's flag of the same
# name over the same query class, composing with exactly the arguments
# its flag composes with. A partial of lib/nabu/mcp/tools.rb, loaded
# after the search tool.
module Nabu
  module MCP
    class Tools
      # const: the --sign composition set (the page is an OR over the sign's values)
      SIGN_ARGS = %w[sign lang license source axis from to century date_basis place kind facets loans lect script
                     limit include_restricted].freeze
      # const: the --charset composition set
      CHARSET_ARGS = %w[charset query max_foreign min_chars lang license source limit include_restricted].freeze
      # const: the --signset composition set
      SIGNSET_ARGS = %w[signset max_foreign lang license source limit include_restricted].freeze
      # const: the character-structure composition set
      CHAR_STRUCTURE_ARGS = %w[radical strokes char_component query lang license source limit
                               include_restricted].freeze
      # const: the --gloss-lines composition set
      GLOSS_LINES_ARGS = %w[gloss_lines query lang license source axis tier limit include_restricted].freeze
      # The sign's reading values named on the page (the rest counted).
      # const: a render cap, the command line's own
      SIGN_VALUES_SHOWN = 12

      SHAPE_SEARCH_SCHEMA = {
        sign: { type: "string",
                description: "Search by one cuneiform sign — a glyph (𒀝), an OSL name (AK, |ŠEŠ.AB|) or an " \
                             "unambiguous reading value: the passages holding any of its reading values. It IS " \
                             "the query: give no query or lemma." },
        charset: { type: "string",
                   description: "Graded reading: only passages whose distinct Han characters all fall inside " \
                                "this set (fold-aware), cleanest first; composes with query." },
        signset: { type: "string",
                   description: "Sign coverage for the cuneiform corpora: only passages whose signs all fall " \
                                "inside this comma-separated set of OSL sign names or values." },
        max_foreign: { type: "integer", minimum: 0, maximum: Query::Graded::MAX_FOREIGN_CEILING, default: 0,
                       description: "With charset or signset: allow this many characters or signs outside the " \
                                    "set per passage; each hit names them." },
        min_chars: { type: "integer", minimum: 0, default: 0,
                     description: "With charset: only passages with at least this many distinct Han characters." },
        radical: { type: "integer", minimum: 1, maximum: 214,
                   description: "Han character filter: passages holding a character of this KangXi radical " \
                                "(1–214); composes with strokes, char_component and query." },
        strokes: { type: "string",
                   description: "Han character filter: a total stroke count N or range A-B (\"8-12\")." },
        char_component: { type: "string",
                          description: "Han character filter: characters containing this component anywhere " \
                                       "in their structure." },
        gloss_lines: { type: "boolean", default: false,
                       description: "Search the token glosses upstream lays on the words (bhsa and achemenet " \
                                    "English, aes and tlhdig German) for query, one hit per passage." }
      }.freeze

      private

      # The shape lane +args+ asks for, or nil.
      def shape_lane(args)
        return :gloss_lines if args["gloss_lines"] == true
        return :sign unless args["sign"].nil?
        return :charset unless args["charset"].nil?
        return :signset unless args["signset"].nil?
        return :char_structure if %w[radical strokes char_component].any? { |key| !args[key].nil? }

        raise InvalidArguments, "max_foreign accompanies charset or signset" if args["max_foreign"].is_a?(Integer) &&
                                                                                args["max_foreign"].positive?
        raise InvalidArguments, "min_chars accompanies charset" if args["min_chars"].is_a?(Integer) &&
                                                                   args["min_chars"].positive?

        nil
      end

      def shape_search(lane, args)
        case lane
        when :gloss_lines then gloss_lines_search(args)
        when :sign then sign_search(args)
        when :charset then charset_search(args)
        when :signset then signset_search(args)
        else char_structure_search(args)
        end
      end

      # The shared opening of a shape lane: the composition check, the
      # licence refusal, the catalogue and index. [catalog, fulltext,
      # license, include_restricted, limit] or a note to return.
      def shape_open(args, lane, allowed)
        lane_conflicts!(args, lane, allowed)
        license = license_arg(args)
        include_restricted = args["include_restricted"] == true
        refused = restricted_license_note(license, include_restricted) and return refused
        catalog = resolve(@catalog) or return note(NO_CORPUS_NOTE)
        fulltext = resolve(@fulltext) or return note(REBUILDING_NOTE)
        Query::SourceScope.validate_source!(catalog, string_arg(args, "source"))
        limit = clamp(args["limit"], default: SEARCH_DEFAULT_LIMIT, max: SEARCH_MAX_LIMIT)
        [catalog, fulltext, license, include_restricted, limit]
      rescue Query::SourceScope::Error => e
        raise InvalidArguments, e.message
      end

      # Rows with the licence fields, held-out classes dropped unless asked.
      def shape_rows(catalog, results, include_restricted, limit)
        kept = include_restricted ? results : results.reject { |r| EXCLUDED_LICENSE_CLASSES.include?(r.license_class) }
        shown = kept.first(limit)
        slugs = sources_by_urn(catalog, shown.map(&:urn))
        rows = shown.map do |result|
          row = { urn: result.urn, language: result.language, license_class: result.license_class,
                  source: slugs[result.urn], document: result.document_title, text: truncate(result.text) }
          yield(row, result)
        end
        [rows, kept.size]
      end

      # -- sign ------------------------------------------------------------------

      def sign_search(args)
        if !args["query"].nil? || !args["lemma"].nil?
          raise InvalidArguments, "sign is itself the query — drop query and lemma"
        end

        opened = shape_open(args, "sign", SIGN_ARGS)
        return opened if opened.is_a?(Hash)

        catalog, fulltext, license, include_restricted, limit = opened
        list = resolve_sign_list or return note(NO_SIGN_LIST_NOTE)
        record = search_sign_record(list, string_arg(args, "sign"))
        values = record.values.map(&:value).uniq
        raise InvalidArguments, "sign #{record.name} carries no reading values" if values.empty?

        from, to, place = search_date(args)
        source, sources = search_scope(args, catalog)
        kind = search_kind(args)
        facets = (search_facets(args) || {}).merge(kind ? { "kind" => kind } : {})
        lect, lects = search_lect(args)
        searcher = Query::Search.new(catalog: catalog, fulltext: fulltext, lects: lects || :auto)
        results = searcher.run_sign(values, lang: args["lang"], license: license, limit: limit + 1, from: from,
                                            to: to, place: place, date_basis: search_date_basis(args),
                                            facets: facets.empty? ? nil : facets, source: source, sources: sources,
                                            loans: string_arg(args, "loans"), lect: lect,
                                            script: search_script(args))
        rows, found = shape_rows(catalog, results, include_restricted, limit) { |row, _result| row }
        shown = values.first(SIGN_VALUES_SHOWN)
        json(sign: { name: record.name, glyph: Query::SignGlyph.shown(record.ucun), values: shown,
                     values_total: values.size }.compact,
             matches: rows,
             note: "#{shape_count_note(rows.size, found)} — passages holding any of the sign's " \
                   "#{values.size} reading values#{" (#{searcher.incomplete_hint})" if searcher.incomplete_hint}")
      rescue Nabu::Error => e
        raise InvalidArguments, e.message
      end

      # The sign a glyph, name or unambiguous value names (the command
      # line's resolution).
      def search_sign_record(list, term)
        record = list.sign_for_glyph(term) || list.sign(term)
        return record if record

        candidates = list.lookup(term)
        return candidates.first if candidates.size == 1
        if candidates.size > 1
          raise InvalidArguments, "sign value #{term.inspect} is ambiguous across " \
                                  "#{candidates.map(&:name).join(' · ')} — give the sign name or glyph"
        end

        raise InvalidArguments, "no OSL sign resolves #{term.inspect} (give a glyph 𒀝, a name AK / |ŠEŠ.AB|, " \
                                "or a reading value)"
      end

      # -- charset / signset ------------------------------------------------------

      def charset_search(args)
        opened = shape_open(args, "charset", CHARSET_ARGS)
        return opened if opened.is_a?(Hash)

        catalog, fulltext, license, include_restricted, limit = opened
        query = string_arg(args, "query")
        outcome = Query::Graded.new(catalog: catalog, fulltext: fulltext).run(
          query, charset: string_arg(args, "charset"), max_foreign: args["max_foreign"].to_i,
                 min_chars: args["min_chars"].to_i, lang: args["lang"], license: license,
                 source: string_arg(args, "source"), limit: limit + 1
        )
        unless outcome.indexed
          return note("character coverage is not indexed yet — the index comes with the next rebuild of the " \
                      "full-text index")
        end

        rows, found = shape_rows(catalog, outcome.results, include_restricted, limit) do |row, result|
          row.merge(characters: result.nchars, strangers: result.foreign)
        end
        json(set_size: outcome.charset_size, matches: rows,
             note: "#{shape_count_note(rows.size, found)} — passages read inside the #{outcome.charset_size}-" \
                   "character set, the fewest characters first#{shape_capped(outcome.capped)}")
      rescue Nabu::Error => e
        raise InvalidArguments, e.message
      end

      def signset_search(args)
        opened = shape_open(args, "signset", SIGNSET_ARGS)
        return opened if opened.is_a?(Hash)

        catalog, fulltext, license, include_restricted, limit = opened
        list = resolve_sign_list or return note(NO_SIGN_LIST_NOTE)
        outcome = Query::SignGraded.new(catalog: catalog, fulltext: fulltext, sign_list: list).run(
          signset: string_arg(args, "signset"), max_foreign: args["max_foreign"].to_i, lang: args["lang"],
          license: license, source: string_arg(args, "source"), limit: limit + 1
        )
        unless outcome.indexed
          return note("sign coverage is not indexed yet — the index comes with the next rebuild of the full-text " \
                      "index once the sign list is held")
        end

        rows, found = shape_rows(catalog, outcome.results, include_restricted, limit) do |row, result|
          row.merge(signs: result.nsigns, strangers: result.foreign)
        end
        json(set_size: outcome.signset_size, matches: rows,
             note: "#{shape_count_note(rows.size, found)} — passages read inside the #{outcome.signset_size}-sign " \
                   "set, the fewest signs first#{shape_capped(outcome.capped)}")
      rescue Nabu::Error => e
        raise InvalidArguments, e.message
      end

      # -- Han character structure -----------------------------------------------

      def char_structure_search(args)
        opened = shape_open(args, "the character filters", CHAR_STRUCTURE_ARGS)
        return opened if opened.is_a?(Hash)

        catalog, fulltext, license, include_restricted, limit = opened
        return note(HAN_SHELF_NOTE) unless catalog.table_exists?(:dictionary_entries)

        outcome = Query::CharSearch.new(catalog: catalog, fulltext: fulltext).run(
          string_arg(args, "query"), radical: int_arg(args, "radical"), strokes: search_strokes(args),
                                     component: string_arg(args, "char_component"), lang: args["lang"],
                                     license: license, source: string_arg(args, "source"), limit: limit + 1
        )
        filters = outcome.labels.join(" AND ")
        return note("no characters match [#{filters}] in the held character dictionaries") if outcome.resolved_empty

        rows, found = shape_rows(catalog, outcome.results, include_restricted, limit) do |row, result|
          row.merge(matched: result.matched)
        end
        json(filters: outcome.labels, characters: outcome.char_count, matches: rows,
             note: "#{shape_count_note(rows.size, found)} — passages holding a character matching [#{filters}] " \
                   "(#{outcome.char_count} characters)#{' — the window was read to its end' if outcome.incomplete}")
      end

      # strokes "N" or "A-B" as [from, to], or nil.
      def search_strokes(args)
        raw = string_arg(args, "strokes") or return nil
        return [raw.to_i, raw.to_i] if raw.match?(/\A\d+\z/)

        pair = raw.match(/\A(\d+)-(\d+)\z/) or raise InvalidArguments, "strokes takes N or A-B (8 or 8-12)"
        [pair[1].to_i, pair[2].to_i].minmax
      end

      # -- gloss lines ---------------------------------------------------------------

      # The token-gloss line lane (Query::GlossLineSearch): the glosses
      # upstream lays on each word, searched as a line per passage.
      def gloss_lines_search(args)
        opened = shape_open(args, "gloss_lines", GLOSS_LINES_ARGS)
        return opened if opened.is_a?(Hash)

        catalog, fulltext, license, include_restricted, limit = opened
        query = string_arg(args, "query") or raise InvalidArguments, "gloss_lines needs a query (king)"
        source, sources = search_scope(args, catalog)
        searcher = Query::GlossLineSearch.new(catalog: catalog, fulltext: fulltext)
        tier = lane_tier_scope(args, source, catalog, bounded: false)
        lane = { lang: args["lang"], license: license, source: source }
        lane_slugs = Array(searcher.scope).map(&:first)
        read = tier_lane_read(tier, lane_slugs, sources)
        results = read[:sources] == [] ? [] : searcher.run(query, **lane, **read, limit: limit + 1)
        rows, = shape_rows(catalog, results, include_restricted, limit) do |row, result|
          row.merge(snippet: result.snippet,
                    words: result.words.map { |form, gloss| { form: form, gloss: gloss } }).merge(credit_field(result))
        end
        payload = { matches: rows,
                    note: lane_note(results, limit, "the token glosses upstream lays on the words; hits are the " \
                                                    "passages", searcher.incomplete_hint),
                    coverage: searcher.scope.map { |slug, passages| { source: slug, passages: passages } } }
        json(with_tier(payload, lane_tier_record(tier, catalog, short: results.size < limit,
                                                                source: source) do |other|
          across = tier_lane_read(other, lane_slugs, sources)
          across[:sources] != [] && searcher.run(query, **lane, **across, limit: 1).any?
        end))
      rescue Query::GlossLineSearch::IndexMissing => e
        note(e.message)
      end

      def shape_count_note(shown, found)
        if found > shown
          "showing #{shown}; more match"
        else
          "#{shown} #{shown == 1 ? 'match' : 'matches'}"
        end
      end

      def shape_capped(capped)
        capped ? "; the candidate window filled — narrow by source or language for the rest" : ""
      end
    end
  end
end
