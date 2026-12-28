# frozen_string_literal: true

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
        "counts, passages per language, dictionaries, dated span and facets."

      LIST_BROWSE = %w[documents authors works sources card].freeze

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
        return json(list_sources_payload(catalog)) if browse == "sources"

        withheld = list_withheld(catalog, source, args, include_restricted)
        return withheld if withheld
        return json(list_card_payload(catalog, source)) if browse == "card"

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
        browse ||= "documents" if string_arg(args, "source")
        unless LIST_BROWSE.include?(browse)
          raise InvalidArguments, "browse is one of #{LIST_BROWSE.join(', ')} (documents needs a source)"
        end
        raise InvalidArguments, "browse documents needs a source" if browse == "documents" && !string_arg(args,
                                                                                                          "source")
        raise InvalidArguments, "browse card needs a source" if browse == "card" && !string_arg(args, "source")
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
