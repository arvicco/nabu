# frozen_string_literal: true

# Nabu::Store::Indexer — the shadow forecast and the shadow build (above-budget rewrites).
# A partial of lib/nabu/store/indexer.rb, which loads it.
module Nabu
  module Store
    module Indexer
      module_function

      # == The shadow forecast: delta-engaged is not delta-priced
      #
      # MEASURED (2026-11-21): a two-source `index refresh` whose ledger
      # priced its per-source slices at ~13 min was killed three times at
      # its watcher deadline — each time deep inside the passages_fts
      # shadow build, a ~95M-row append into a fresh table with the fts
      # governor consolidating the shadow's level-0 segments as it grew.
      # The refreshed slices were the DELTA; the shadow is the whole
      # index, so the stage that dominated the run was the one the
      # deadline never priced, and a kill inside it discards everything
      # (the orphan shadow is dropped at the next entry; the governor's
      # relief chunks run inside the build's commit groups) — kill + retry
      # restarted from zero. A clean never-kill run took 73m33s.
      #
      # So the refresh PREDICTS the shadow before it starts, from the very
      # state refresh_source!/refresh_sources! decide on: each member's
      # write counts (fts_write_counts — rows written, rows the index holds
      # among the doomed; the exact heal diff over a pending marker) run
      # through the same classifier (fts_write_path) against
      # +rewrite_ceiling+ and +ledger+'s priced forecast; a wave whose
      # summed counts classify :shadow takes ONE corpus-scoped shadow, else
      # each member decides alone. Returns one ShadowForecast per predicted
      # build — +scope+ the ledger scope the build records under (the slug,
      # or "corpus" for a wave), +slugs+ the refreshed sources it serves,
      # +rows+ the rows the shadow will hold (the sidecar's rows outside the
      # members plus the members' live rows: exactly what build_fts_shadow!
      # writes). Empty when no shadow is coming. Read-only; whole-slice
      # grain only (the `index refresh` shape — a sync's load delta is not
      # known before its load, so the sync preflight never forecasts).
      ShadowForecast = Data.define(:scope, :slugs, :rows)

      # Both halves of the refresh's forecast from ONE read of each
      # member's counts (the sidecar diff walks the source once):
      # +shadows+ — the ShadowForecast list above; +writes+ — { slug =>
      # FtsWritePath } the decision each member's passages_fts write will
      # take (:shadow for every member of a forecast wave shadow), which the
      # preflight prices by its rows (IndexPreflight.price_write).
      # +diff+ is the run's grain (slice_plan's sidecar diff — what `index
      # refresh` runs unless told --whole-slice).
      FtsForecast = Data.define(:shadows, :writes)

      def fts_forecasts(catalog:, fulltext:, slugs:, rewrite_ceiling: REWRITE_CEILING, ledger: nil, diff: false)
        none = FtsForecast.new(shadows: [], writes: {})
        return none unless incremental_ready?(fulltext) && fts_contentless?(fulltext)

        source_ids = catalog[:sources].where(slug: slugs.uniq).to_hash(:slug, :id)
        members = slugs.uniq.select { |slug| source_ids[slug] }
        counts = members.to_h { |slug| [slug, forecast_counts(catalog, fulltext, slug, source_ids[slug], diff: diff)] }
        ids_of = ->(group) { group.map { |slug| source_ids[slug] } }
        path_of = lambda do |group|
          fts_write_path(catalog, fulltext, member_ids: ids_of.call(group),
                                            written: group.sum { |slug| counts[slug][0] },
                                            deleted: group.sum { |slug| counts[slug][1] }, ceiling: rewrite_ceiling,
                                            ledger: ledger)
        end
        if members.size > 1 && path_of.call(members).path == :shadow
          writes = members.to_h do |slug|
            [slug, FtsWritePath.new(path: :shadow, written: counts[slug][0], deleted: counts[slug][1], forecast: nil)]
          end
          return FtsForecast.new(shadows: [shadow_forecast(catalog, fulltext, "corpus", members, ids_of.call(members))],
                                 writes: writes)
        end

        writes = members.to_h { |slug| [slug, path_of.call([slug])] }
        shadows = members.filter_map do |slug|
          next unless writes[slug].path == :shadow

          shadow_forecast(catalog, fulltext, slug, [slug], ids_of.call([slug]))
        end
        FtsForecast.new(shadows: shadows, writes: writes)
      end

      # == The load's forecast — before the parse, by what it will add
      #
      # A load's price is set before its parse runs, so the refresh's own
      # forecast (above) cannot answer yet. What the price CAN know is the
      # rows the load will add (+added_rows+ — the caller's count of the
      # fetched payloads × the source's passages per document) and which
      # grain the index step will take: with the source's sidecar rows on
      # record the step diffs (sidecar_delta) and an add-only load is a
      # pure append of +added_rows+; without them (+diff+ false, or a slice
      # the sidecar cannot answer for) it rewrites the whole slice — every
      # indexed row doomed — and past the ceiling that is the whole-index
      # shadow, whose rows (+shadow_rows+: the sidecar's rows outside the
      # source plus the source's rows after the load) the price must carry.
      # nil when the index cannot take an incremental step at all (absent
      # tables, the legacy shape: the full-rebuild fallback is priced by
      # its own gate). Read-only.
      # +quick+ (the sync preflight's read — IndexPreflight
      # .whole_slice_forecasts): skips the shadow's readiness walk (65 s on
      # the live library, 2026-12-21; a shadow is then forecast as if the
      # sidecar were ready — the run still checks it at its decision and
      # writes in place when not) and reads the shadow's rows from the
      # index's averages record in O(1) where it answers (shadow_rows_at's
      # read) instead of counting the sidecar.
      LoadForecast = Data.define(:write, :shadow_rows)

      def fts_load_forecast(catalog:, fulltext:, slug:, added_rows:, rewrite_ceiling: REWRITE_CEILING, ledger: nil,
                            diff: true, quick: false)
        return nil unless incremental_ready?(fulltext) && fts_contentless?(fulltext)

        source_id = catalog[:sources].where(slug: slug).get(:id)
        # The diff grain needs the source's slice WHOLLY recorded — the
        # readiness test's own completeness predicate, never "any sidecar
        # row" (a partial record diffs nothing it cannot name).
        recorded = source_id && !fulltext[ROW_SHAS_TABLE].where(source_id: source_id).empty? &&
                   fts_membership_recorded?(catalog, fulltext, source_id)
        written, deleted =
          if source_id.nil? || (diff && recorded) then [added_rows, 0]
          else
            whole = live_passages(catalog).where(Sequel[:documents][:source_id] => source_id).count
            [whole + added_rows, fts_deleted_rows(catalog, fulltext, source_id, ids: nil)]
          end
        write = fts_write_path(catalog, fulltext, member_ids: [source_id].compact, written: written, deleted: deleted,
                                                  ceiling: rewrite_ceiling, ledger: ledger, check_ready: !quick)
        LoadForecast.new(write: write, shadow_rows: (load_shadow_rows(fulltext, source_id, write, quick) if
          write.path == :shadow))
      end

      def load_shadow_rows(fulltext, source_id, write, quick)
        total = (FtsStructure.total_rows(fulltext, TABLE) if quick)
        return [total - write.deleted, 0].max + write.written if total

        fulltext[ROW_SHAS_TABLE].exclude(source_id: source_id).count + write.written
      end

      def fts_shadow_forecasts(**) = fts_forecasts(**).shadows

      # == The held shadow: an unattended run never walks into it
      #
      # MEASURED (2026-12-12): a re-sync far behind upstream was priced
      # from its slice's last run (seconds); after the parse its rewrite
      # passed the ceiling and the writer took the whole-index shadow —
      # ~149M rows re-derived, ~70 min — holding the catalog's write
      # window, unattended. So refresh_source! takes a +shadow_gate+: at
      # the moment the write path is decided, a :shadow decision is handed
      # to the gate with the rows the shadow would hold (shadow_rows_at);
      # a gate answering :hold stops the refresh BEFORE its first write —
      # the slice marked pending (the ordinary heal marker, so `index
      # doctor` lists it and `index refresh` heals it), and ShadowHeld
      # raised carrying the decision and the rows for the caller's line.
      class ShadowHeld < Nabu::Error
        attr_reader :slug, :decision, :rows

        def initialize(slug:, decision:, rows:)
          @slug = slug
          @decision = decision
          @rows = rows
          super("#{slug}: index step held before the whole-index shadow (~#{rows} rows)")
        end
      end

      # The rows a single-source shadow would hold, read in O(1) where the
      # index's averages record answers (its row total, less the rows the
      # run deletes, plus the rows it writes — fts_path_forecast's read),
      # else counted from the sidecar (shadow_forecast's definition).
      def shadow_rows_at(fulltext, source_id, decision)
        total = FtsStructure.total_rows(fulltext, TABLE)
        return [total - decision.deleted, 0].max + decision.written if total

        fulltext[ROW_SHAS_TABLE].exclude(source_id: source_id).count + decision.written
      end

      def fts_write_forecasts(**) = fts_forecasts(**).writes

      # A member's [written, deleted] as its refresh would count them — the
      # whole slice by query on the rewrite grain; the exact heal diff when
      # a pending marker makes the run a heal; the sidecar diff on the
      # +diff+ grain.
      def forecast_counts(catalog, fulltext, slug, source_id, diff: false)
        plan = (slice_plan(catalog, fulltext, slug: slug, source_id: source_id, diff: diff) if
          diff || slice_pending?(fulltext, slug))
        fts_write_counts(catalog, fulltext, source_id, plan: plan)
      end

      def shadow_forecast(catalog, fulltext, scope, members, member_ids)
        recorded = fulltext[ROW_SHAS_TABLE].exclude(source_id: member_ids).count
        live = shadow_catalog_rows(catalog)
               .where(Sequel[:passages][:withdrawn] => false, Sequel[:documents][:withdrawn] => false)
               .where(Sequel[:documents][:source_id] => member_ids).count
        ShadowForecast.new(scope: scope, slugs: members, rows: recorded + live)
      end

      # -- the shadow build (SHADOW_TABLE note) -----------------------------

      # The sidecar names every OTHER source's indexed membership, row for
      # row (fts_membership_recorded? per source — a partial record is not
      # membership). One doclist walk per source with indexed rows: ~26 s
      # over the whole 148M-row live index (measured 2026-12-12), once per
      # shadow decision; stops at the first source that cannot vouch.
      def shadow_ready?(catalog, fulltext, source_id)
        return false unless fulltext.table_exists?(ROW_SHAS_TABLE)

        catalog[:sources].exclude(id: source_id).select_map(:id).all? do |other|
          fts_membership_recorded?(catalog, fulltext, other)
        end
      end

      # Build SHADOW_TABLE as an append-only linear pass (class note):
      # every sidecar-recorded row of the other sources, re-derived from
      # the catalog by id, then the refreshing source's live rows. Batch-
      # ticked, governed, committed every SHADOW_COMMIT_BATCHES batches.
      # Returns the rows written. +source_id+ may be one id or a wave's
      # array of them (refresh_sources!): the refreshed set's live rows,
      # everyone else's recorded ones.
      def build_fts_shadow!(catalog:, fulltext:, source_id:, progress: nil, ledger: nil)
        fulltext.drop_table?(SHADOW_TABLE)
        fulltext.run(CREATE_TABLE.sub("passages_fts", SHADOW_TABLE.to_s))
        slugs = source_slugs(catalog)
        governor = FtsGovernor.new(fulltext: fulltext, table: SHADOW_TABLE, progress: progress, ledger: ledger)
        count = 0
        shadow_rows(catalog, fulltext, source_id).each_slice(BATCH_SIZE * SHADOW_COMMIT_BATCHES) do |group|
          fulltext.transaction do
            group.each_slice(BATCH_SIZE) do |batch|
              fulltext[SHADOW_TABLE].multi_insert(
                batch.map { |row| fts_row(row, language: true, source_slugs: slugs, contentless: true) }
              )
              count += batch.size
              progress&.load_tick(count, 0) if batch.size == BATCH_SIZE
              governor.tick!
            end
          end
        end
        checkpoint_wal!(fulltext, progress: progress)
        count
      end

      # The swap: one transaction drops the old table whole (pages to the
      # freelist — no tombstones, no merges) and renames the shadow over
      # it (fts5's xRename carries its shadow tables along).
      def swap_fts_shadow!(fulltext)
        fulltext.transaction do
          fulltext.drop_table(TABLE)
          fulltext.rename_table(SHADOW_TABLE, TABLE)
        end
      end

      # The shadow's row stream: the sidecar-keyed membership of the other
      # sources (paged by rowid — never the whole id set in memory), then
      # the refreshing source's live rows.
      def shadow_rows(catalog, fulltext, source_id)
        Enumerator.new do |y|
          last = 0
          loop do
            others = fulltext[ROW_SHAS_TABLE].exclude(source_id: source_id)
            page = others.where { rowid > last }.order(:rowid).limit(BATCH_SIZE).select_map(:rowid)
            break if page.empty?

            shadow_catalog_rows(catalog).where(Sequel[:passages][:id] => page).each { |row| y << row }
            last = page.last
          end
          shadow_catalog_rows(catalog)
            .where(Sequel[:passages][:withdrawn] => false, Sequel[:documents][:withdrawn] => false)
            .where(Sequel[:documents][:source_id] => source_id).each { |row| y << row }
        end
      end

      # The lean four-column row fts_row needs — no liveness filter: a
      # recorded row the old table still holds (a withdrawal not yet
      # refreshed) is membership the shadow must keep.
      def shadow_catalog_rows(catalog)
        catalog[:passages]
          .join(:documents, id: Sequel[:passages][:document_id])
          .select(Sequel[:passages][:text_search].as(:text_normalized), Sequel[:passages][:id].as(:passage_id),
                  Sequel[:passages][:language], Sequel[:documents][:source_id].as(:source_id))
      end

      # Whether this refresh writes the source's trigram slice at all:
      # flagged now, or indexed by the last build (refresh_trigram_slice's
      # own hands-off rule).
      def trigram_touched?(fulltext, slug, fuzzy_slugs)
        fuzzy_slugs.include?(slug) || !fulltext[TRIGRAM_SCOPE_TABLE].where(slug: slug).empty?
      end

      # The rows this refresh writes into the trigram lane — what the
      # in-place row budget measures. At the delta grain that is the
      # changed rows, EXCEPT on config drift (flagged now but outside the
      # lane's scope, or the reverse): refresh_trigram_delta then rewrites
      # the source's whole slice, so a large newly flagged source counts
      # its every live passage, never the handful the load changed.
      def trigram_write_rows(catalog, fulltext, slug, fuzzy_slugs, ids, delta_grain:)
        return ids.size unless delta_grain

        in_scope = !fulltext[TRIGRAM_SCOPE_TABLE].where(slug: slug).empty?
        return ids.size if fuzzy_slugs.include?(slug) == in_scope

        source_live_count(catalog, slug)
      end
    end
  end
end
