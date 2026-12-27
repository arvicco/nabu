# frozen_string_literal: true

require "json"
require_relative "passage_facet_builder"
require_relative "../facet_map"
require_relative "../arabic_roots"
require_relative "../romanization_keys"

module Nabu
  module Store
    # Populates the dictionary-entry grain of the facet surface (migration
    # 046: entry_facet_values + entry_facets) from the loaded entries'
    # annotations_json under config/facet_map.yml's entry_fields — the
    # PassageFacetBuilder mold at entry grain. A pure catalog projection:
    # the DictionaryLoader already persisted every entry's adapter-emitted
    # annotations (f(canonical)), so the pass re-reads the catalog, never
    # canonical, and `nabu rebuild` regenerates both tables.
    #
    # Projection rules are PassageFacetBuilder's, shared verbatim (one
    # implementation of "what a facet value is"): a String/Numeric, an
    # Array of them, or {"value", "ref"} objects; values verbatim, deduped
    # per (entry, facet, value, ref); withdrawn entries contribute nothing.
    #
    # Scale: the shelves this lane serves run to hundreds of thousands of
    # entries (JMdict 218k) and the kaikki shelves to millions, so the walk
    # never holds a shelf's payloads at once — it reads the annotated live
    # entry ids (NULL annotations_json, the common case, is never fetched),
    # then their JSON in id slices by primary key.
    #
    # Keyed rules ({facet, keys} in entry_fields): beside the verbatim
    # value, the rule's comparison-key scheme mints DERIVED key values
    # under FacetMap.key_facets(facet) — the strict key under <facet>_key,
    # the loose fallback key under <facet>_loose_key (one per head; a
    # Lane heading listing several roots keys each). A fold of the
    # verbatim value, re-derived by every builder pass like the rest, so
    # the lookup that probes it (Query::RootLink) reads precompiled rows
    # through the (facet, value) index — never a scan.
    #
    # A slug pattern in the config ("wiktionary-*", FacetMap::PATTERN_MARK)
    # rules every catalog source it matches; the walk takes the literal
    # sources first, then the pattern-ruled ones in slug order.
    #
    # Lifecycle: wholesale per source (every value row belongs to one
    # source) — #refresh_source! is SyncRunner's post-load seam, #rebuild!
    # clears both tables and re-projects every ruled source.
    module EntryFacetBuilder
      # What one rebuild projected: entries carrying ≥1 facet pair, total
      # pairs, distinct dictionary values.
      Summary = Data.define(:entries, :rows, :values)

      # scheme name → (value → [[strict, loose], …]); one per FacetMap::KEY_SCHEMES.
      KEY_SCHEMES = {
        "arabic-root" => ->(value) { Nabu::ArabicRoots.heading_keys(value) },
        "romanization" => ->(value) { Nabu::RomanizationKeys.keys(value) }
      }.freeze

      # Entries whose JSON is fetched per primary-key slice, and pairs per
      # multi-row insert.
      PAGE = 2_000
      INSERT_SLICE = 5_000

      module_function

      # One transaction in the write window (BuilderWrite): a projection
      # that comes out empty where the last build held rows is rolled back
      # and fails. No facet map (the lane-off posture) declares no rows, so
      # an empty result is legitimate there.
      def rebuild!(catalog:, facet_map: nil, page: PAGE)
        BuilderWrite.replace!(catalog, builder: "entry facets", rows: -> { catalog[:entry_facets] },
                                       allow_empty: facet_map.nil?) do
          catalog[:entry_facets].delete
          catalog[:entry_facet_values].delete
          totals = [0, 0, 0]
          slugs = facet_map ? facet_map.entry_slugs(catalog[:sources].order(:slug).select_map(:slug)) : []
          slugs.each do |slug|
            source_id = catalog[:sources].where(slug: slug).get(:id)
            next if source_id.nil?

            project_source(catalog, source_id, facet_map.entry_fields_for(slug), page,
                           schemes: facet_map.entry_keys_for(slug))
              .each_with_index { |count, i| totals[i] += count }
          end
          Summary.new(entries: totals[0], rows: totals[1], values: totals[2])
        end
      end

      # Drop +slug+'s slice and re-project it when ruled; returns the pairs
      # written (0 for an unknown or unruled source).
      def refresh_source!(catalog:, slug:, facet_map: nil, page: PAGE)
        source_id = catalog[:sources].where(slug: slug).get(:id)
        return 0 if source_id.nil?

        # In the write window (BuilderWrite); one source's slice may
        # honestly be empty.
        BuilderWrite.write!(catalog, builder: "entry facets") do
          drop_source(catalog, source_id)
          fields = facet_map&.entry_fields_for(slug)
          fields ? project_source(catalog, source_id, fields, page, schemes: facet_map.entry_keys_for(slug))[1] : 0
        end
      end

      def drop_source(catalog, source_id)
        value_ids = catalog[:entry_facet_values].where(source_id: source_id).select(:id)
        catalog[:entry_facets].where(value_id: value_ids).delete
        catalog[:entry_facet_values].where(source_id: source_id).delete
      end

      # One source's ruled fields → dictionary values + pairs. Returns
      # [entries, rows, values].
      def project_source(catalog, source_id, fields, page, schemes: nil)
        dictionary = {}
        buffer = []
        entries = 0
        rows = 0
        annotated_ids(catalog, source_id).each_slice(page) do |slice|
          catalog[:dictionary_entries].where(id: slice).select_map(%i[id annotations_json]).each do |entry_id, json|
            annotations = JSON.parse(json)
            keys = PassageFacetBuilder.facet_keys(annotations, fields) + derived_keys(annotations, fields, schemes)
            next if keys.empty?

            entries += 1
            keys.each do |key|
              buffer << [dictionary[key] ||= insert_value(catalog, source_id, key), entry_id]
            end
            rows += flush(catalog, buffer) if buffer.size >= INSERT_SLICE
          end
        end
        rows += flush(catalog, buffer)
        [entries, rows, dictionary.size]
      end

      # The [key facet, key, nil] triples a keyed rule derives from the
      # field's verbatim value(s) — strict then loose, deduped.
      def derived_keys(annotations, fields, schemes)
        return [] if schemes.nil? || !annotations.is_a?(Hash)

        schemes.flat_map do |field, scheme|
          strict_facet, loose_facet = FacetMap.key_facets(fields.fetch(field))
          raw = annotations[field]
          (raw.is_a?(Array) ? raw : [raw]).flat_map do |element|
            value, = PassageFacetBuilder.value_and_ref(element)
            next [] unless value

            KEY_SCHEMES.fetch(scheme).call(value).flat_map do |strict, loose|
              [[strict_facet, strict, nil], [loose_facet, loose, nil]]
            end
          end
        end.uniq
      end

      # The live, annotated entries of +source_id+'s dictionaries, id order.
      def annotated_ids(catalog, source_id)
        dictionary_ids = catalog[:dictionaries].where(source_id: source_id).select_map(:id)
        return [] if dictionary_ids.empty?

        catalog[:dictionary_entries].where(dictionary_id: dictionary_ids, withdrawn: false)
                                    .exclude(annotations_json: nil)
                                    .select_map(:id).sort
      end

      def insert_value(catalog, source_id, (facet, value, ref))
        catalog[:entry_facet_values].insert(source_id: source_id, facet: facet, value: value, ref: ref)
      end

      def flush(catalog, buffer)
        return 0 if buffer.empty?

        count = buffer.size
        catalog[:entry_facets].import(%i[value_id entry_id], buffer)
        buffer.clear
        count
      end
    end
  end
end
