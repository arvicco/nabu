# frozen_string_literal: true

require_relative "catalog_join"
require_relative "language_aliases"
require_relative "shelf_names"

module Nabu
  module Query
    # The author and work browse behind `nabu list --authors` / `--works`
    # and the assistant's list tool: who wrote what the library holds and
    # which works it holds, each with the number of live documents behind
    # it, paged (limit + offset) with the exact total of the filtered
    # whole.
    #
    # Authors are the documents' `author` facet values (what each source
    # states, never a merged person); works are the work registry's rows
    # (Store::WorkRegistry — a work is filed there once the library holds
    # it more than once), counted by their live holdings. Both read
    # live documents only (withdrawn ones are not held content) and keep
    # out documents whose effective licence class is in +exclude+ — the
    # assistant surface passes its held-out classes, so a private holding
    # is never named or counted there. Order: most documents first, then
    # by name.
    class Browse
      # A caller-fixable problem (unknown source): the message names the
      # nearest real names.
      class Error < Nabu::Error; end

      include CatalogJoin # license_expr (the shared licence rule)

      AUTHOR_FACET = "author"

      Page = Data.define(:rows, :total)
      AuthorRow = Data.define(:author, :documents)
      # +author+ / +exact+ (only on an author's works): the author name the
      # row was matched on, and whether that name is the one asked for
      # (any case) or merely contains it.
      WorkRow = Data.define(:key, :title, :language, :documents, :author, :exact) do
        def initialize(author: nil, exact: nil, **) = super
      end

      def initialize(catalog:)
        @catalog = catalog
      end

      # The works registry is a derived table a catalog may not carry yet.
      def works_available? = @catalog.table_exists?(:works) && @catalog.table_exists?(:work_documents)

      # Author facet values with their live document counts.
      def authors(source: nil, lang: nil, prefix: nil, limit: 50, offset: 0, exclude: [])
        facet = Sequel[:document_facets]
        dataset = visible_documents(source: source, lang: lang, exclude: exclude)
                  .join(:document_facets, document_id: Sequel[:documents][:id])
                  .where(facet[:facet] => AUTHOR_FACET)
        dataset = dataset.where(Sequel.ilike(facet[:value], "#{escape_like(prefix)}%")) if prefix
        grouped = dataset.group(facet[:value])
                         .select(facet[:value].as(:author),
                                 Sequel.function(:count, Sequel[:documents][:id]).distinct.as(:documents))
        page(grouped, limit, offset, facet[:value]) do |row|
          AuthorRow.new(author: row[:author], documents: row[:documents])
        end
      end

      # Registered works with their live holdings (in +source+ when named).
      # With +author+ (the name or part of it, any case), that author's
      # works: the registered works holding a document the author is named
      # on, and each of the author's documents no registered work holds
      # (a work held once), keyed by its document urn.
      def works(source: nil, lang: nil, prefix: nil, limit: 50, offset: 0, exclude: [], author: nil)
        if author
          return works_by_author(author, source: source, lang: lang, prefix: prefix, limit: limit, offset: offset,
                                         exclude: exclude)
        end

        work = Sequel[:works]
        dataset = visible_documents(source: source, lang: nil, exclude: exclude)
                  .join(:work_documents, document_id: Sequel[:documents][:id])
                  .join(:works, id: Sequel[:work_documents][:work_id])
        dataset = dataset.where(work[:language] => LanguageAliases.variants(lang)) if lang
        if prefix
          pattern = "#{escape_like(prefix)}%"
          dataset = dataset.where(Sequel.ilike(work[:title], pattern) | Sequel.ilike(work[:key], pattern))
        end
        grouped = dataset.group(work[:id])
                         .select(work[:key], work[:title], work[:language],
                                 Sequel.function(:count, Sequel[:documents][:id]).distinct.as(:documents))
        page(grouped, limit, offset, work[:title]) do |row|
          WorkRow.new(key: row[:key], title: row[:title], language: row[:language], documents: row[:documents])
        end
      end

      private

      # The name asked for is matched as a whole name first (any case):
      # its works lead, then the works of every name merely containing it
      # ("Vergil" in Polydore Vergil, the Appendix Vergiliana), each row
      # naming the author it was matched on.
      def works_by_author(author, source:, lang:, prefix:, limit:, offset:, exclude:)
        facet = Sequel[:document_facets]
        matched = visible_documents(source: source, lang: nil, exclude: exclude)
                  .join(:document_facets, document_id: Sequel[:documents][:id])
                  .where(facet[:facet] => AUTHOR_FACET)
                  .where(Sequel.ilike(facet[:value], "%#{escape_like(author)}%"))
                  .select(Sequel[:documents][:id], Sequel[:documents][:urn], Sequel[:documents][:title],
                          Sequel[:documents][:language], facet[:value].as(:author))
                  .all
        wanted = author.to_s.strip.downcase
        names = matched.group_by { |doc| doc[:id] }.transform_values do |group|
          values = group.map { |doc| doc[:author] }.uniq
          values.find { |value| value.downcase == wanted } || values.min
        end
        docs = matched.uniq { |doc| doc[:id] }
        ids = docs.map { |doc| doc[:id] }
        filed, filed_ids = author_registry_works(ids, source: source, exclude: exclude, names: names, wanted: wanted)
        rows = filed + docs.reject { |doc| filed_ids.include?(doc[:id]) }.map do |doc|
          name = names.fetch(doc[:id])
          WorkRow.new(key: doc[:urn], title: doc[:title], language: doc[:language], documents: 1,
                      author: name, exact: name.downcase == wanted)
        end
        rows = rows.select { |row| LanguageAliases.variants(lang).include?(row.language) } if lang
        if prefix
          start = prefix.to_s.strip.downcase
          rows = rows.select { |row| [row.title, row.key].any? { |name| name.to_s.downcase.start_with?(start) } }
        end
        rows = rows.sort_by { |row| [row.exact ? 0 : 1, -row.documents, row.title.to_s, row.key] }
        shown = rows.drop(offset.to_i)
        Page.new(rows: limit.to_i.positive? ? shown.first(limit.to_i) : shown, total: rows.size)
      end

      # The registered works holding any of +ids+, with their live
      # holdings, and the ids they hold; each work under the author name
      # of its documents (+names+: id => name), the asked-for one when a
      # document carries it.
      def author_registry_works(ids, source:, exclude:, names:, wanted:)
        return [[], Set.new] if ids.empty? || !works_available?

        work = Sequel[:works]
        held = @catalog[:work_documents].where(document_id: ids).select_map(%i[work_id document_id])
        filed_ids = held.to_set(&:last)
        by_work = held.group_by(&:first).transform_values do |pairs|
          values = pairs.map { |_, id| names.fetch(id) }.uniq
          values.find { |value| value.downcase == wanted } || values.min
        end
        work_ids = @catalog[:work_documents].where(document_id: ids).select(:work_id)
        rows = visible_documents(source: source, lang: nil, exclude: exclude)
               .join(:work_documents, document_id: Sequel[:documents][:id])
               .join(:works, id: Sequel[:work_documents][:work_id])
               .where(work[:id] => work_ids)
               .group(work[:id])
               .select(work[:id].as(:work_id), work[:key], work[:title], work[:language],
                       Sequel.function(:count, Sequel[:documents][:id]).distinct.as(:documents))
               .all.map do |row|
                 name = by_work.fetch(row[:work_id])
                 WorkRow.new(key: row[:key], title: row[:title], language: row[:language], documents: row[:documents],
                             author: name, exact: name.downcase == wanted)
               end
        [rows, filed_ids]
      end

      def visible_documents(source:, lang:, exclude:)
        dataset = @catalog[:documents]
                  .join(:sources, id: Sequel[:documents][:source_id])
                  .where(Sequel[:documents][:withdrawn] => false)
        dataset = dataset.where(Sequel[:sources][:id] => source_id!(source)) if source
        dataset = dataset.where(Sequel[:documents][:language] => LanguageAliases.variants(lang)) if lang
        dataset = dataset.exclude(license_expr => exclude) unless exclude.nil? || exclude.empty?
        dataset
      end

      def source_id!(slug)
        id = @catalog[:sources].where(slug: slug).get(:id)
        return id if id

        raise Error, ShelfNames.new(catalog: @catalog).unknown_message(slug)
      end

      # One page of a grouped dataset: the exact number of groups, then
      # the rows at +offset+ (most documents first, then +name+).
      def page(grouped, limit, offset, name, &)
        total = @catalog.from(grouped.as(:browse)).count
        rows = grouped.order(Sequel.desc(Sequel.function(:count, Sequel[:documents][:id]).distinct), name)
        rows = rows.limit(limit, offset.to_i) if limit.to_i.positive?
        rows = rows.offset(offset.to_i) if !limit.to_i.positive? && offset.to_i.positive?
        Page.new(rows: rows.all.map(&), total: total)
      end

      def escape_like(text)
        text.to_s.strip.gsub(/[\\%_]/) { |char| "\\#{char}" }
      end
    end
  end
end
