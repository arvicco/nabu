# frozen_string_literal: true

require "json"

module Nabu
  module Store
    # The loans posting (migration 062: passage_loans): the per-passage
    # loan-origin counts a language-contact source stores under its
    # passages' "loans" annotation ({code => token count}, CopticTtParser)
    # projected into one row per (code, passage), so a library-wide
    # `search --loans CODE` reads the code's passages as one primary-key
    # range instead of probing every live passage's annotations, and
    # `list SOURCE --loans` censuses the source's rows without a JSON walk.
    # A pure catalog projection like EntityIndex: the loader already
    # persisted every passage's annotations (f(canonical)), so the pass
    # re-reads the catalog, never canonical, and `nabu rebuild` (both
    # flavours) regenerates the table; the post-load sync refresh keeps a
    # source's slice current.
    #
    # Projection rules: every key of the passage's "loans" object with a
    # positive integer count mints one row — the code verbatim, code_key
    # its downcase (the facet's case-insensitive rule), tokens the count.
    # Withdrawn passages and passages of withdrawn documents contribute
    # nothing; an unreadable annotation mints nothing.
    #
    # Scope: SOURCES — an explicit roster, so a rebuild probes the
    # loan-bearing slices only, never the whole passages table. A new
    # adapter emitting the layer joins the list in the same change.
    module LoanIndex
      TABLE = :passage_loans

      # The annotation key the parsers write the counts under.
      ANNOTATION = "loans"

      # Live census 2026-12-21 (`list coptic-scriptorium --loans`): grc
      # 56,581 passages · 132,913 tokens; hbo 16,715 · 23,951; egy 692;
      # lat 544; arc 274; Akkadian 95; Arabic, Persian, Phoenician a few —
      # the only source carrying the layer.
      SOURCES = %w[coptic-scriptorium].freeze

      # Projected rows per insert statement; documents per catalog read.
      INSERT_SLICE = 5_000
      DOCUMENT_SLICE = 200

      # What one rebuild projected: passages carrying ≥1 loan, rows.
      Summary = Data.define(:passages, :rows)

      module_function

      # nil-safe: false on a catalog predating migration 062.
      def available?(catalog)
        !catalog.nil? && catalog.table_exists?(TABLE)
      end

      # Built and non-empty — the library-wide reads' gate (an absent or
      # empty table keeps the bounded per-source paths).
      def populated?(catalog)
        available?(catalog) && !catalog[TABLE].empty?
      end

      # Whether the table holds rows of +source_id+ — the per-source reads'
      # gate: a source outside the roster (or not yet projected) keeps the
      # read-in-place path.
      def covers_source?(catalog, source_id)
        available?(catalog) && !catalog[TABLE].where(source_id: source_id).empty?
      end

      # Clear the table and project every rostered source. nil on a
      # catalog predating migration 062 (read and refresh paths never
      # migrate; the next write path or rebuild builds the table).
      def rebuild!(catalog:, sources: SOURCES)
        return nil unless available?(catalog)

        # One transaction in the write window (BuilderWrite): a posting that
        # comes out empty where the last build held rows is rolled back and
        # fails. An empty roster declares no rows: legitimate there.
        BuilderWrite.replace!(catalog, builder: "loan index", rows: -> { catalog[TABLE] },
                                       allow_empty: sources.empty?) do
          catalog[TABLE].delete
          passages = 0
          rows = 0
          sources.each do |slug|
            source_id = catalog[:sources].where(slug: slug).get(:id)
            next if source_id.nil?

            counted, written = project_source(catalog, source_id)
            passages += counted
            rows += written
          end
          Summary.new(passages: passages, rows: rows)
        end
      end

      # Drop +slug+'s slice and re-project it when rostered; returns the
      # rows written (0 for an unknown or unrostered source).
      def refresh_source!(catalog:, slug:, sources: SOURCES)
        return 0 unless available?(catalog)

        source_id = catalog[:sources].where(slug: slug).get(:id)
        return 0 if source_id.nil?

        catalog.transaction do
          catalog[TABLE].where(source_id: source_id).delete
          sources.include?(slug) ? project_source(catalog, source_id)[1] : 0
        end
      end

      # Up to +limit+ distinct passage ids carrying +code+ (case-insensitive)
      # after passage id +after+, ascending — one primary-key range read.
      def passage_ids(catalog, code:, after: 0, limit: INSERT_SLICE)
        catalog[TABLE].where(code_key: code.to_s.downcase)
                      .where { passage_id > after }
                      .order(:passage_id).distinct.limit(limit)
                      .select_map(:passage_id)
      end

      # One source's passages → rows. Returns [passages, rows]. The LIKE
      # probe skips the JSON parse for passages carrying no loans layer.
      def project_source(catalog, source_id)
        buffer = []
        passages = 0
        rows = 0
        probe = Sequel.like(:annotations_json, %(%"#{ANNOTATION}"%))
        document_ids = catalog[:documents].where(source_id: source_id, withdrawn: false)
                                          .order(:id).select_map(:id)
        document_ids.each_slice(DOCUMENT_SLICE) do |slice|
          catalog[:passages].where(document_id: slice, withdrawn: false).where(probe)
                            .select_map(%i[id document_id annotations_json])
                            .each do |passage_id, document_id, json|
            counts = counts_of(json)
            next if counts.empty?

            passages += 1
            counts.each do |code, tokens|
              buffer << [code.downcase, passage_id, code, document_id, source_id, tokens]
            end
            rows += flush(catalog, buffer) if buffer.size >= INSERT_SLICE
          end
        end
        [passages, rows + flush(catalog, buffer)]
      end

      # { code => positive token count } of one passage's annotations; {}
      # for none or unreadable JSON.
      def counts_of(json)
        annotations = JSON.parse(json || "{}")
        loans = annotations.is_a?(Hash) ? annotations[ANNOTATION] : nil
        return {} unless loans.is_a?(Hash)

        loans.select do |code, tokens|
          code.is_a?(String) && !code.strip.empty? && tokens.is_a?(Integer) && tokens.positive?
        end
      rescue JSON::ParserError
        {}
      end

      def flush(catalog, buffer)
        return 0 if buffer.empty?

        count = buffer.size
        catalog[TABLE].import(%i[code_key passage_id code document_id source_id tokens], buffer)
        buffer.clear
        count
      end
    end
  end
end
