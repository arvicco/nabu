# frozen_string_literal: true

require_relative "../../source_registry"

# Nabu::MCP::Tools — the nabu_list tool. A partial of
# lib/nabu/mcp/tools.rb, the registry that loads it.
module Nabu
  module MCP
    class Tools
      LIST_DESCRIPTION =
        "Browse what the library holds, paged — the `nabu list` enumerations. `browse`: " \
        "\"documents\" (one `source`'s documents in urn order, each with title, language and licence " \
        "class; filters lang, license, from/to/century, withdrawn), \"authors\" (the authors the " \
        "documents name, with their document counts) or \"works\" (works the library holds more than " \
        "once, with their holdings; with `author`, that author's works, each held once included); " \
        "authors and works take an optional `source`, `lang` and a `prefix` " \
        "(the name's first letters, any case), most documents first. Every page carries `total` (the " \
        "exact number of rows under the filters) and `offset`; pass offset = offset + rows to read on. " \
        "nabu_status names the sources; nabu_show reads a document's urn. \"sources\" is the census: " \
        "every source with its documents, passages, dictionary entries, languages and licence classes, " \
        "each under the heading of the map of sources (Greek & Latin, Slavic, …) with its description; " \
        "\"card\" is one `source`'s card (the bare `nabu list SOURCE`): its description, licence, " \
        "counts, passages per language, dictionaries, dated span and facets. A `source`'s shelves: " \
        "\"entries\" lists a dictionary source's entries in order (headword and gloss; `source` may " \
        "name one dictionary, lsj; `prefix` and `lang` narrow), \"collections\" its documents per " \
        "collection, \"loans\" its loan-origin census (with `loans`, a code, the documents carrying " \
        "that code's loanwords, most first). \"by_date\" is the whole library's dated documents per " \
        "century, each with its sources. `tier` narrows the census of sources to core or print."

      LIST_BROWSE = %w[documents authors works sources card entries collections loans by_date].freeze
      # The browse values that read one named source's shelf.
      # const: the enumeration vocabulary, code not corpus
      LIST_SHELF_BROWSE = %w[entries collections loans].freeze

      # census: 200000, 2026-12-27, tokens — model-context norms (H5/H6, tools.rb)
      LIST_DEFAULT_LIMIT = 20
      LIST_MAX_LIMIT = 100

      LIST_SCHEMA = {
        type: "object",
        properties: {
          browse: { type: "string", enum: LIST_BROWSE,
                    description: "What to list (default documents when a source is given)." },
          source: { type: "string", description: "A source slug (nabu_status names them)." },
          lang: { type: "string", description: "One language code (grc, lat…)." },
          prefix: { type: "string", description: "authors/works: the name's first letters, any case." },
          author: { type: "string",
                    description: "works: one author's works (the name or part of it, any case), works " \
                                 "held once included; the exact name's first, then names containing it, " \
                                 "each row with its `author` and `match` (exact or contains)." },
          license: { type: "string", enum: LICENSE_CLASSES, description: "documents: one licence class." },
          from: { type: "integer", description: "documents: earliest year (BCE negative)." },
          to: { type: "integer", description: "documents: latest year (BCE negative)." },
          century: { type: "integer", description: "documents: one century (-5 = 5th c. BCE)." },
          withdrawn: { type: "boolean", default: false,
                       description: "documents: only the withdrawn or retired ones." },
          loans: { type: "string",
                   description: "loans: a loan-origin code (grc, hbo…) — the documents carrying its loanwords " \
                                "instead of the census." },
          tier: { type: "string", enum: SourceRegistry::TIERS,
                  description: "sources: only the sources of one index tier (core, or print — the printed " \
                               "books of 1500–1800)." },
          limit: { type: "integer", minimum: 1, maximum: LIST_MAX_LIMIT, default: LIST_DEFAULT_LIMIT,
                   description: "Rows per page." },
          offset: { type: "integer", minimum: 0, default: 0, description: "Rows to skip first." },
          include_restricted: INCLUDE_RESTRICTED_SCHEMA
        },
        additionalProperties: false
      }.freeze

      LIST_NO_WORKS_NOTE = "the work registry is not built in this catalogue yet — the next rebuild builds it"

      private

      # nabu_list: Query::List#documents and Query::Browse under one paged
      # shape. Held-out licence classes are never listed or counted unless
      # include_restricted.
      def list_browse(args)
        browse = list_mode(args)
        source = string_arg(args, "source")
        limit = clamp(args["limit"], default: LIST_DEFAULT_LIMIT, max: LIST_MAX_LIMIT)
        offset = list_offset(args)
        catalog = resolve(@catalog) or return note(NO_CORPUS_NOTE)
        include_restricted = args["include_restricted"] == true
        exclude = include_restricted ? [] : EXCLUDED_LICENSE_CLASSES
        return json(list_sources_payload(catalog, tier: string_arg(args, "tier"))) if browse == "sources"
        return list_by_date(catalog) if browse == "by_date"

        withheld = list_withheld(catalog, source, args, include_restricted)
        return withheld if withheld
        return json(list_card_payload(catalog, source)) if browse == "card"
        return list_shelf(browse, catalog, args, source, limit, offset) if LIST_SHELF_BROWSE.include?(browse)

        page = list_page(browse, catalog, args, source: source, limit: limit, offset: offset, exclude: exclude)
        return page if page.is_a?(Hash)

        json(type: "list", browse: browse, source: source, author: string_arg(args, "author"), total: page.total,
             offset: offset, rows: page.rows.map { |row| list_row(row) }, note: list_note(page, offset, limit))
      rescue Query::List::Error, Query::Browse::Error => e
        raise InvalidArguments, e.message
      end

      def list_mode(args)
        browse = string_arg(args, "browse")
        browse ||= "works" if string_arg(args, "author")
        browse ||= "loans" if string_arg(args, "loans")
        browse ||= "documents" if string_arg(args, "source")
        unless LIST_BROWSE.include?(browse)
          raise InvalidArguments, "browse is one of #{LIST_BROWSE.join(', ')} (documents needs a source)"
        end
        raise InvalidArguments, "browse documents needs a source" if browse == "documents" && !string_arg(args,
                                                                                                          "source")
        raise InvalidArguments, "browse card needs a source" if browse == "card" && !string_arg(args, "source")

        list_shelf_args!(browse, args)
        raise InvalidArguments, "author names whose works to list — browse works" if string_arg(args, "author") &&
                                                                                     browse != "works"

        browse
      end

      def list_offset(args)
        offset = int_arg(args, "offset") || 0
        raise InvalidArguments, "offset is a whole number of 0 or more" if offset.negative?

        offset
      end

      # A licence class this surface holds out, asked by name or as the
      # named source's own class: a note, never rows.
      def list_withheld(catalog, source, args, include_restricted)
        return nil if include_restricted

        license = license_arg(args)
        klass = license if EXCLUDED_LICENSE_CLASSES.include?(license)
        klass ||= source && catalog[:sources].where(slug: source).get(:license_class)
        return nil unless EXCLUDED_LICENSE_CLASSES.include?(klass)

        note("#{source || 'that licence class'} is #{klass}, which this surface excludes by default " \
             "(private/restricted material must never leak casually). Pass include_restricted: true only " \
             "if the requester understands and will honor the restriction.")
      end

      def list_page(browse, catalog, args, source:, limit:, offset:, exclude:)
        if browse == "documents"
          from, to, = search_date(args)
          return Query::List.new(catalog: catalog).documents(
            source, lang: string_arg(args, "lang"), license: license_arg(args), from: from, to: to,
                    withdrawn_only: args["withdrawn"] == true, limit: limit, offset: offset, exclude: exclude
          )
        end
        list_refuse_document_filters!(args, browse)
        browser = Query::Browse.new(catalog: catalog)
        return note(LIST_NO_WORKS_NOTE) if browse == "works" && !browser.works_available? && !string_arg(args, "author")

        scope = { source: source, lang: string_arg(args, "lang"), prefix: string_arg(args, "prefix"),
                  limit: limit, offset: offset, exclude: exclude }
        return browser.authors(**scope) if browse == "authors"

        browser.works(**scope, author: string_arg(args, "author"))
      end

      # The arguments a source's shelves and the census by date take, each
      # refused elsewhere: a shelf needs its source, loans and tier belong
      # to their own lists, and the by-date census is the whole library's.
      def list_shelf_args!(browse, args)
        if LIST_SHELF_BROWSE.include?(browse) && !string_arg(args, "source")
          raise InvalidArguments, "browse #{browse} needs a source"
        end
        raise InvalidArguments, "loans names a code for browse loans" if string_arg(args, "loans") && browse != "loans"
        raise InvalidArguments, "tier narrows the census of sources — browse sources" if
          args["tier"] && browse != "sources"

        given = %w[source lang prefix author license from to century].reject { |key| args[key].nil? }
        if browse == "by_date" && !given.empty?
          raise InvalidArguments, "by_date is the whole library's census — not with #{given.join(', ')}"
        end
        return unless %w[entries loans].include?(browse) && args["offset"].is_a?(Integer) && args["offset"].positive?

        raise InvalidArguments, "#{browse} lists from the first row; raise limit to read further"
      end

      # A source's shelves: its dictionary entries in order, its documents
      # per collection, its loan-origin census or one code's documents.
      def list_shelf(browse, catalog, args, source, limit, _offset)
        query = Query::List.new(catalog: catalog)
        case browse
        when "entries" then list_entries(catalog, query, args, source, limit)
        when "collections"
          counts = query.collections(source)
          return note("#{source}'s document addresses carry no collection") if counts.nil?

          rows = counts.sort_by { |name, documents| [-documents, name] }
                       .map { |name, documents| { collection: name, documents: documents } }
          json(type: "list", browse: "collections", source: source, total: rows.size, rows: rows)
        else list_loans(query, args, source, limit)
        end
      end

      def list_entries(catalog, query, args, source, limit)
        found = Query::ShelfNames.new(catalog: catalog).resolve(source)
        slug, dictionary = found ? [found.source, found.dictionary] : [source, nil]
        page = query.entries(slug, prefix: string_arg(args, "prefix"), lang: string_arg(args, "lang"), limit: limit,
                                   dictionary: dictionary)
        return note("#{slug} holds no dictionary entries — browse documents lists its texts") if page.nil?

        rows = page.rows.map do |row|
          { headword: row.headword, gloss: truncate(row.gloss.to_s.gsub(/\s+/, " ").strip),
            dictionary: row.dictionary_slug, language: row.language, kin: row.kin }.compact
        end
        json(type: "list", browse: "entries", source: slug, dictionary: dictionary, total: page.total,
             rows: rows, note: list_note(page, 0, limit)).compact
      end

      def list_loans(query, args, source, limit)
        code = string_arg(args, "loans")
        if code.nil?
          rows = query.loans_census(source).map(&:to_h)
          note = rows.empty? ? "no loan annotations in #{source}'s passages" : "tokens borrowed per origin code"
          return json(type: "list", browse: "loans", source: source, total: rows.size, rows: rows, note: note)
        end

        page = query.loan_documents(source, code: code, limit: limit)
        json(type: "list", browse: "loans", source: source, loans: code, total: page.total,
             rows: page.rows.map(&:to_h), note: list_note(page, 0, limit))
      end

      # The whole library's dated documents per century (Query::List
      # #by_date_census), each century with its sources.
      def list_by_date(catalog)
        return note(VOCAB_NO_TIMELINE_NOTE) unless catalog.table_exists?(:document_axes)

        census = Query::List.new(catalog: catalog).by_date_census
        rows = census.buckets.map do |bucket|
          { century: bucket.label, documents: bucket.documents,
            sources: bucket.sources.map { |slug, documents| { source: slug, documents: documents } } }
        end
        json(type: "list", browse: "by_date", total: rows.size, rows: rows, dated_documents: census.dated_documents,
             live_documents: census.total_documents, multi_century: census.multi_century,
             note: "a document counts in the century of its earliest year; undated documents are absent")
      end

      def list_refuse_document_filters!(args, browse)
        given = %w[license from to century].reject { |key| args[key].nil? }
        given << "withdrawn" if args["withdrawn"] == true
        return if given.empty?

        raise InvalidArguments, "#{given.join(', ')} filter documents — not #{browse}"
      end

      def list_row(row)
        case row
        when Query::Browse::AuthorRow then { author: row.author, documents: row.documents }
        when Query::Browse::WorkRow
          # author / match: present on an author's works — the name the row
          # was matched on, "exact" (the name asked for) or "contains".
          work = { title: row.title, key: row.key, language: row.language, documents: row.documents }
          if row.author
            work.merge(author: row.author, match: row.exact ? "exact" : "contains")
          else
            work
          end
        when Query::List::DossierRow then { code: row.code, name: row.name, family: row.family }.compact
        else
          payload = { urn: row.urn, title: row.title, language: row.language, license_class: row.license_class }
          payload[:withdrawn] = true if row.withdrawn
          payload[:retired] = true if row.retired
          payload
        end
      end

      def list_note(page, offset, limit)
        return "nothing past row #{offset} (#{page.total} in all)" if page.rows.empty? && offset.positive?
        return "none match" if page.rows.empty?

        last = offset + page.rows.size
        tail = last < page.total ? " — offset #{last} reads the next #{limit}" : ""
        "rows #{offset + 1}–#{last} of #{page.total}#{tail}"
      end
    end
  end
end
