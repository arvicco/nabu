# frozen_string_literal: true

require "json"

module Nabu
  module Store
    module TimelineBuilder
      # Passage-grain typed dates from a declared registry of sources whose
      # PASSAGES carry a date the source states for the passage's own text
      # — an inscription's printed date, an archive record's stated day.
      # The catalog-annotation stance of OpenmghCharterDates (annotations
      # are load-verified f(canonical) — no re-parse here), generalized to
      # a per-source annotation key and date shape; the openMGH charters
      # keep their own lane (its probe, its volume envelope).
      #
      # Each dated passage → one row, passage_seq_from = passage_seq_to =
      # its sequence, date_class NULL (the artifact class: the passage's
      # own date, beside whatever the document's lanes claim). No document
      # envelope: both sources' documents already carry a document-grain
      # row of their own (the metadata lane).
      #
      # Shapes:
      #
      #   :bounds   the annotation is {"not_before", "not_after", "raw"}
      #             (either bound may be open); raw-only → counted
      #             +unbounded+, never rowed. The place annotation, when
      #             declared, rides as place_name verbatim.
      #
      #   :year_in_force   the annotation is a record's stated date: "raw"
      #             (the clause), and a Gregorian "year" when the record
      #             states one. Records stating only a month or a day leave
      #             the year to the records before them (the archive's own
      #             convention), so such a record lies between the year in
      #             force and the next year a later record states — the
      #             document's own date envelope (metadata "date") bounding
      #             either end, the same bracketing the adapter builds that
      #             envelope with. A record stating its year rows that year.
      #
      # axis_source is "<slug>-<grain>", NOT the bare slug — MetadataDates
      # refresh deletes by the bare slug, and the lanes must never orphan
      # each other's rows.
      module PassageDates
        REGISTRY = {
          # Gai's inscriptions (Ollett's TEI): each inscription's head prints
          # its date and find-place; the adapter mines them at parse.
          "kannada-texts" => { axis_source: "kannada-texts-inscriptions", key: "date", place_key: "place",
                               shape: :bounds },
          # The Manbun rōtō: each record's opening clause (ManrotoDates).
          "manroto" => { axis_source: "manroto-records", key: "entry_date", shape: :year_in_force },
          # The Valois letters (mcvf-ppchf): each letter's date marker, on
          # its opening passage (McvfPpchf.letter_date).
          "mcvf-ppchf" => { axis_source: "mcvf-ppchf-letters", key: "letter_date", place_key: "letter_place",
                            shape: :bounds }
        }.freeze

        BATCH = 2_000

        module_function

        # {slug => {documents:, passages:, unbounded:}} over every registered
        # source the catalog holds.
        def build(catalog:)
          REGISTRY.each_with_object({}) do |(slug, spec), out|
            counts = build_source(catalog, slug, spec)
            out[slug] = counts if counts
          end
        end

        # The per-source seam (the MetadataDates contract): drop this
        # source's passage rows, re-project. Returns rows inserted; 0 for an
        # unregistered slug.
        def refresh_source!(catalog:, slug:)
          spec = REGISTRY[slug] or return 0

          # The drop and the lane's rows in one transaction in the write
          # window (BuilderWrite); a source with no dated passage honestly
          # empties its lane.
          counts = BuilderWrite.write!(catalog, builder: "passage dates") do
            catalog[:document_axes].where(axis_source: spec[:axis_source]).delete
            build_source(catalog, slug, spec)
          end
          counts ? counts[:passages] : 0
        end

        def build_source(catalog, slug, spec)
          source_id = catalog[:sources].where(slug: slug).get(:id) or return nil

          counts = { documents: 0, passages: 0, unbounded: 0 }
          buffer = []
          catalog[:documents].where(source_id: source_id, withdrawn: false).order(:id)
                             .select_map(%i[id metadata_json]).each do |id, metadata_json|
            rows = document_rows(catalog, id, metadata_json, spec, counts)
            next if rows.empty?

            counts[:documents] += 1
            counts[:passages] += rows.size
            buffer.concat(rows)
            next if buffer.size < BATCH

            catalog[:document_axes].multi_insert(buffer)
            buffer = []
          end
          catalog[:document_axes].multi_insert(buffer) unless buffer.empty?
          counts
        end

        # [[sequence, annotations Hash], …] of the document's passages that
        # carry the declared key (a LIKE probe, then the exact key check).
        def dated_passages(catalog, document_id, key)
          catalog[:passages]
            .where(document_id: document_id, withdrawn: false)
            .where(Sequel.like(:annotations_json, %(%"#{key}"%)))
            .order(:sequence).select_map(%i[sequence annotations_json])
            .filter_map do |sequence, json|
              annotations = JSON.parse(json.to_s)
              [sequence, annotations] if annotations.is_a?(Hash) && annotations[key].is_a?(Hash)
            end
        end

        def document_rows(catalog, document_id, metadata_json, spec, counts)
          passages = dated_passages(catalog, document_id, spec[:key])
          return [] if passages.empty?

          claims = case spec[:shape]
                   when :bounds then bounds_claims(passages, spec)
                   when :year_in_force then year_in_force_claims(passages, spec, document_envelope(metadata_json))
                   end
          claims.filter_map do |sequence, claim|
            next row(document_id, sequence, claim, spec) if claim

            counts[:unbounded] += 1
            nil
          end
        end

        # [[sequence, claim-or-nil], …]; a claim is {not_before:,
        # not_after:, raw:, place:}.
        def bounds_claims(passages, spec)
          passages.map do |sequence, annotations|
            date = annotations[spec[:key]]
            low = date["not_before"]
            high = date["not_after"]
            claim = if low || high
                      { not_before: low, not_after: high, raw: date["raw"],
                        place: spec[:place_key] && annotations[spec[:place_key]] }
                    end
            [sequence, claim]
          end
        end

        def year_in_force_claims(passages, spec, envelope)
          opening, closing = envelope
          years = passages.map { |_, annotations| annotations[spec[:key]]["year"] }
          in_force = opening
          passages.each_with_index.map do |(sequence, annotations), index|
            date = annotations[spec[:key]]
            stated = years[index]
            in_force = stated if stated
            low, high = stated ? [stated, stated] : [in_force, years[(index + 1)..].compact.first || closing]
            claim = if low.nil? && high.nil?
                      nil
                    else
                      { not_before: [low, high].compact.min, not_after: [low, high].compact.max,
                        raw: date["raw"], place: nil }
                    end
            [sequence, claim]
          end
        end

        # The document's own [not_before, not_after] (metadata "date").
        def document_envelope(metadata_json)
          date = JSON.parse(metadata_json.to_s)["date"]
          date.is_a?(Hash) ? date.values_at("not_before", "not_after") : [nil, nil]
        rescue JSON::ParserError
          [nil, nil]
        end

        # NB: every row carries the SAME column set (multi_insert takes its
        # columns from the first row).
        def row(document_id, sequence, claim, spec)
          { document_id: document_id, not_before: claim[:not_before], not_after: claim[:not_after],
            precision: claim[:not_before] == claim[:not_after] ? "year" : "range",
            date_raw: claim[:raw], place_name: claim[:place],
            passage_seq_from: sequence, passage_seq_to: sequence, axis_source: spec[:axis_source] }
        end
      end
    end
  end
end
