# frozen_string_literal: true

require "json"

module Nabu
  module Store
    # Populates the catalog's document_facets table (P17-2, migration 009 —
    # the genre facet, edh-survey §4.3) from the loaded documents'
    # metadata_json "facets" key. A post-load pass like the TimelineBuilder, but
    # reading the CATALOG rather than canonical: the loader already persisted
    # each document's adapter-emitted facets (themselves f(canonical) — the
    # parser reads the record's own EAGLE terms, the adapter joins the CSV
    # raw codes), so the rebuild pass is a cheap projection, no canonical
    # re-parse. Wired into Rebuild#run after the timeline; facets = f(catalog) =
    # f(canonical), and `nabu rebuild` regenerates the table (the invariant).
    #
    # Full-rebuild semantics: drop every row we own (never FOREIGN_FACETS),
    # re-project. Rows are skinny
    # (document_id, facet, value, raw) with no bookkeeping columns — the
    # drop-and-rebuild lifecycle of the derived indexes. Withdrawn documents
    # contribute no rows (facets feed corpus-facing filters, which never see
    # withdrawn documents anyway).
    # P104-1 adds a SECOND projection lane beside the adapter-
    # emitted "facets" key: Nabu::FacetMap's per-source metadata-field →
    # facet declarations, projected from the same catalog scan discipline
    # (values verbatim, arrays one row per element, absence mints
    # nothing) — so a source whose axis-shaped fields already ride
    # metadata_json facets WITHOUT a canonical re-parse.
    module FacetBuilder
      # What one rebuild projected: distinct faceted documents + total rows.
      Summary = Data.define(:documents, :rows)

      INSERT_SLICE = 2_000

      # Documents per keyset page of the adapter-facet scan.
      PAGE = 1_000

      # Facets another builder owns in document_facets, never ours to drop:
      # "lect" is Store::LectFacets' materialized resolution, its lect_stats
      # census derived in the same breath. Unscoped deletes here dropped it
      # (the 2026-11-12 lect-stats drift class): every sync's per-source
      # refresh darkened that source's lect rows while the census kept
      # counting them, and a builders-only incremental re-run, which skips
      # LectFacets, darkened the axis corpus-wide. (KindBuilder's "kind"
      # stays ours to drop: it re-projects from our rows directly behind us
      # in every flow, and an adapter may emit its own "kind" facet.)
      FOREIGN_FACETS = %w[lect].freeze

      module_function

      # Drop and re-project. The cheap substring probe skips the JSON parse
      # for the facet-less majority; metadata_json is our own canonical_json
      # output, so a parse failure is real corruption and honestly raises.
      # The drop and the re-projection are ONE transaction (BuilderWrite):
      # it used to commit per multi-row statement after a committed drop, so
      # a reader saw the table empty or half-built for the whole pass, and
      # a pass that found nothing left it empty. The WAL grows with the
      # table for the pass (the passage-facet lane's shape); a projection
      # that comes out empty where the last build held rows is rolled back
      # and fails.
      def rebuild!(catalog:, facet_map: nil, page: PAGE)
        seen = {}
        rows = 0
        owned = -> { catalog[:document_facets].exclude(facet: FOREIGN_FACETS + [KindBuilder::FACET]) }
        BuilderWrite.replace!(catalog, builder: "facets", rows: owned) do
          catalog[:document_facets].exclude(facet: FOREIGN_FACETS).delete
          rows = RowBuffer.into(catalog[:document_facets], transaction: false) do |buffer|
            each_faceted_document(catalog[:documents].where(withdrawn: false), page) do |id, facets|
              seen[id] = true
              insert_facets(buffer, id, facets)
            end
          end
          (facet_map&.sources || []).each do |slug|
            rows += project_metadata_fields(catalog, slug, facet_map.fields_for(slug), seen)
          end
        end
        Summary.new(documents: seen.size, rows: rows)
      end

      # The per-source seam (P47-r3, the lane-drift audit): drop this
      # source's facet rows, re-project its facet-bearing documents —
      # SyncRunner calls it post-load so the facet lane never lags a sync
      # (before this, facets refreshed only at full rebuild; EDR, IIP,
      # Elephantine and the Sefaria Rabbinic wave all served zero facet
      # rows until the next rebuild).
      def refresh_source!(catalog:, slug:, facet_map: nil, page: PAGE)
        source_id = catalog[:sources].where(slug: slug).get(:id)
        return 0 if source_id.nil?

        doc_ids = catalog[:documents].where(source_id: source_id).select(:id)
        # The drop and the re-projection in one transaction in the write
        # window (BuilderWrite); one source's slice may honestly be empty.
        BuilderWrite.write!(catalog, builder: "facets") do
          catalog[:document_facets].where(document_id: doc_ids).exclude(facet: FOREIGN_FACETS).delete
          live = catalog[:documents].where(source_id: source_id, withdrawn: false)
          rows = RowBuffer.into(catalog[:document_facets], transaction: false) do |buffer|
            each_faceted_document(live, page) { |id, facets| insert_facets(buffer, id, facets) }
          end
          fields = facet_map&.fields_for(slug)
          rows += project_metadata_fields(catalog, slug, fields, {}) if fields
          rows
        end
      end

      # Each live document carrying a non-empty "facets" hash, streamed in
      # id order by keyset paging (never the whole facet-bearing set in
      # memory). Id order is the order both scans always returned rows in
      # (a rowid scan, or the source_id index — rowid-ordered within one
      # source), so facet rows keep their ids.
      def each_faceted_document(documents, page)
        documents
          .where(Sequel.like(:metadata_json, '%"facets"%'))
          .select(:id, :metadata_json)
          .order(:id)
          .paged_each(rows_per_fetch: page, strategy: :filter) do |doc|
            facets = JSON.parse(doc[:metadata_json])["facets"]
            next unless facets.is_a?(Hash) && !facets.empty?

            yield doc[:id], facets
          end
      end

      # The FacetMap lane (P104-1): one source's declared metadata fields
      # → facet rows, batched (okhc projects 1.2M documents through
      # here). +seen+ collects distinct faceted document ids for the
      # rebuild Summary; values project verbatim (raw stays NULL — the
      # value IS the upstream claim), deduped per (document, facet,
      # value). paged_each keeps the 1.2M-row scan off the heap.
      def project_metadata_fields(catalog, slug, fields, seen)
        source_id = catalog[:sources].where(slug: slug).get(:id)
        return 0 if source_id.nil?

        rows = 0
        buffer = []
        catalog[:documents]
          .where(source_id: source_id, withdrawn: false)
          .exclude(metadata_json: nil)
          .select(:id, :metadata_json)
          .order(:id)
          .paged_each do |doc|
            field_rows = metadata_field_rows(doc[:id], JSON.parse(doc[:metadata_json]), fields)
            next if field_rows.empty?

            seen[doc[:id]] = true
            buffer.concat(field_rows)
            if buffer.size >= INSERT_SLICE
              catalog[:document_facets].multi_insert(buffer)
              rows += buffer.size
              buffer = []
            end
          end
        catalog[:document_facets].multi_insert(buffer) unless buffer.empty?
        rows + buffer.size
      end

      def metadata_field_rows(document_id, metadata, fields)
        rows = []
        emitted = {}
        fields.each do |field, facet|
          Array(field_value(metadata, field)).each do |value|
            value = value.to_s
            next if value.strip.empty? || emitted[[facet, value]]

            emitted[[facet, value]] = true
            rows << { document_id: document_id, facet: facet, value: value, raw: nil }
          end
        end
        rows
      end

      # A top-level field, or — for a dotted name absent as a literal key
      # ("ndl_catalog.author_names") — one level into a nested hash: the
      # labeled cross-source record shape (HonkokuNdlCatalog). A non-hash
      # parent yields nothing.
      def field_value(metadata, field)
        return metadata[field] if metadata.key?(field) || !field.include?(".")

        parent, child = field.split(".", 2)
        nested = metadata[parent]
        nested.is_a?(Hash) ? nested[child] : nil
      end

      # A facet entry carries a singular "value" (EDH, EDR, Elephantine…)
      # or a plural "values" array (IIP — one row per value; P47-r3, the
      # lane-drift audit: the singular-only reader left IIP dark through a
      # full rebuild). +rows+ is the lane's RowBuffer.
      def insert_facets(rows, document_id, facets)
        facets.each do |facet, entry|
          # A bare string is an honest single-value claim (the sefaria
          # shelf id); the {raw, value(s)} hash remains the richer shape.
          if entry.is_a?(String)
            rows.insert(document_id: document_id, facet: facet, value: entry, raw: nil)
            next
          end
          # A bare array is the plural claim without a raw (the DIGAR
          # books' genre headings): one row per distinct non-empty value.
          if entry.is_a?(Array)
            entry.map(&:to_s).reject { |value| value.strip.empty? }.uniq.each do |value|
              rows.insert(document_id: document_id, facet: facet, value: value, raw: nil)
            end
            next
          end
          next unless entry.is_a?(Hash)

          values = entry.key?("values") ? Array(entry["values"]) : [entry["value"]]
          values.compact.each do |value|
            rows.insert(document_id: document_id, facet: facet, value: value, raw: entry["raw"])
          end
        end
      end
    end
  end
end
