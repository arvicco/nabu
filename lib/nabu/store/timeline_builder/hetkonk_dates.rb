# frozen_string_literal: true

require_relative "hetkonk_records"

module Nabu
  module Store
    module TimelineBuilder
      # The Konkordanz lane: a JOIN between the held Hittite manuscripts and
      # the hetkonk module's catalogue records (HetkonkRecords), keyed by the
      # publication siglum (or, for an unpublished fragment, the inventory
      # number) both sides carry — the tlhdig and hittite-glossed urns end in
      # the manuscript's file name ("urn:nabu:tlhdig:526:kultinv:kub.25.23+",
      # "urn:nabu:hittite-glossed:ibot.4.72+"), and the Konkordanz names the
      # same fragment "KUB 25.23". A join ("+") is dated and placed by the
      # fragment its name leads with.
      #
      # Each joined manuscript gains ONE derived row: the script date as a
      # band (precision "era", date_class "attributed" — a third-party
      # reference work's dating of the tablet, the Gregory–Aland precedent,
      # never the holding source's claim) and the findspot site as
      # place_name, either half alone when the other is absent; axis_source
      # "<slug>-hetkonk", date_raw naming the Konkordanz entry, its script
      # date and its findspot cell verbatim. A record with neither ("k.A.",
      # findspot "---") mints nothing.
      #
      # Counted per target, never guessed: +documents+ (rows minted),
      # +unmatched+ (no Konkordanz record under the manuscript's name),
      # +uninformative+ (a record with no script date and no findspot).
      #
      # Derived by construction: f(canonical/hetkonk + loaded urns) — no
      # re-parse. It runs inside the timeline rebuild (rebuild, incremental
      # rebuild, builders:refresh) and after a sync of a target or of the
      # module (refresh_source!). An absent module tree is a clean no-op.
      module HetkonkDates
        MODULE_SLUG = HetkonkRecords::SLUG
        AXIS_SUFFIX = "-hetkonk"
        PRECISION = "era"
        DATE_CLASS = "attributed" # Query::DateBasis::ATTRIBUTED (pinned by test)
        # const: the keyset page size of the urn scan (the ITKC lane's).
        BATCH = 2_000
        TARGETS = { "tlhdig" => "urn:nabu:tlhdig:", "hittite-glossed" => "urn:nabu:hittite-glossed:" }.freeze

        module_function

        # {slug => {documents:, unmatched:, uninformative:}}.
        def build(catalog:, canonical_dir:)
          index = HetkonkRecords.index(File.join(canonical_dir, MODULE_SLUG))
          TARGETS.to_h { |slug, prefix| [slug, build_target(catalog, slug, prefix, index)] }
        end

        # The per-source seam: a sync of a target re-derives its slice; a
        # sync of the module re-derives both; any other slug is a no-op.
        # Returns the rows minted.
        def refresh_source!(catalog:, canonical_dir:, slug:)
          slugs = slug == MODULE_SLUG ? TARGETS.keys : [slug] & TARGETS.keys
          return 0 if slugs.empty?

          index = HetkonkRecords.index(File.join(canonical_dir, MODULE_SLUG))
          slugs.sum do |target|
            catalog[:document_axes].where(axis_source: target + AXIS_SUFFIX).delete
            build_target(catalog, target, TARGETS.fetch(target), index)[:documents]
          end
        end

        def build_target(catalog, slug, prefix, index)
          counts = { documents: 0, unmatched: 0, uninformative: 0 }
          return counts if index.empty?

          each_batch(catalog, prefix) do |batch|
            rows = batch.filter_map { |id, urn| row_for(id, urn, index, counts, slug) }
            catalog[:document_axes].multi_insert(rows) unless rows.empty?
          end
          counts
        end

        def row_for(id, urn, index, counts, slug)
          record = index[HetkonkRecords.key(urn.split(":").last)]
          if record.nil?
            counts[:unmatched] += 1
            return nil
          end
          band = HetkonkRecords.band(record)
          site = HetkonkRecords.site(record)
          if band.nil? && site.nil?
            counts[:uninformative] += 1
            return nil
          end
          counts[:documents] += 1
          { document_id: id, not_before: band&.first, not_after: band&.last,
            precision: band && PRECISION, date_class: DATE_CLASS, date_raw: raw(record),
            place_name: site, axis_source: slug + AXIS_SUFFIX }
        end

        def raw(record)
          name = [record.publication, record.inventory].compact.uniq.join(" = ")
          "Košak, Konkordanz der hethitischen Keilschrifttafeln: #{name} — Datierung #{record.script}; " \
            "Fundort #{record.findspot}"
        end

        # Live documents under +prefix+, BATCH at a time in urn order
        # (keyset on the unique urn index): yields [[id, urn], …].
        def each_batch(catalog, prefix)
          upper = prefix[0..-2] + (prefix[-1].ord + 1).chr
          scope = catalog[:documents].where(withdrawn: false)
                                     .where(Sequel[:urn] >= prefix).where(Sequel[:urn] < upper)
          last = nil
          loop do
            page = scope.order(:urn).limit(BATCH)
            page = page.where(Sequel[:urn] > last) if last
            batch = page.select_map(%i[id urn])
            break if batch.empty?

            yield batch
            last = batch.last[1]
          end
        end
      end
    end
  end
end
