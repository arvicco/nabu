# frozen_string_literal: true

# Nabu::Store::Indexer — the trigram and CJK lanes (rebuild + slice refresh).
# A partial of lib/nabu/store/indexer.rb, which loads it.
module Nabu
  module Store
    module Indexer
      module_function

      # Drop and rebuild the trigram fragment index (class note) over the live
      # passages of the +fuzzy_slugs+ sources, and record that scope. A second
      # streaming pass rather than a branch in the main one: the scope is a
      # small subset of the corpus, and the fts/lemma pass stays untouched.
      # Returns the number of passages trigram-indexed.
      # The lane lives in its own file (Store::Lanes): the build readies the
      # lane schema and qualifies its DDL; the inserts stay unqualified.
      # The build runs through Lanes.build!'s crash-honest swap: a fresh
      # file, renamed over the serving one only once complete.
      def rebuild_trigram!(catalog:, fulltext:, fuzzy_slugs:)
        Lanes.build!(fulltext, Lanes::TRIGRAM) do |schema|
          fulltext.run(create_trigram_sql(schema))
          fulltext.create_table(Lanes.qualified(Lanes::TRIGRAM, TRIGRAM_SCOPE_TABLE)) do
            String :slug, null: false
          end

          count = 0
          fulltext.transaction do
            fulltext[TRIGRAM_SCOPE_TABLE].multi_insert(fuzzy_slugs.map { |slug| { slug: slug } })
            trigram_passages(catalog, fuzzy_slugs).each_slice(BATCH_SIZE) do |batch|
              fulltext[TRIGRAM_TABLE].multi_insert(batch.map { |row| index_row(row) })
              count += batch.size
            end
          end
          count
        end
      end

      # REBUILD-CADENCE (the 2026-11-11 maintenance ruling): the
      # rebuild-side lane refresh — with rebuild!'s own corpus stage, the
      # ONLY cjk writers. Rebuilds the lane WHOLE (drop + linear append:
      # no tombstones, no merge debt against a standing structure) when
      # the built scope drifted from the config flags, a flagged source
      # replayed, or the lane is missing; returns nil untouched otherwise.
      # The incremental rebuild calls this after its replays; syncs and
      # refreshes never do (their one lane write is the arrival append of
      # a source flagged since the build — CjkAppend note below).
      def refresh_cjk_lane!(catalog:, fulltext:, cjk_slugs:, replayed_slugs:, progress: nil)
        flags = cjk_slugs.sort
        scope = fulltext.table_exists?(CJK_SCOPE_TABLE) &&
                fulltext[CJK_SCOPE_TABLE].select_map(:slug).sort
        return nil if scope == flags && !replayed_slugs.intersect?(flags)

        rebuild_cjk!(catalog: catalog, fulltext: fulltext, cjk_slugs: cjk_slugs, progress: progress)
      end

      # Drop and rebuild the CJK bigram lane (CJK_TABLE note) over the live
      # passages of the +cjk_slugs+ sources, and record that scope — the
      # announced, batch-ticked linear append (insert_cjk_batches). Returns
      # the number of passages indexed (runless passages contribute none).
      def rebuild_cjk!(catalog:, fulltext:, cjk_slugs:, progress: nil)
        # A flagless build is an instant table mint — announcing it would
        # only pollute the rebuild's stage record.
        progress&.stage("cjk bigram lane: rebuilding over #{cjk_slugs.size} flagged sources") if
          cjk_slugs.any?
        # Its own file, built through the crash-honest swap (Store::Lanes):
        # a death anywhere in here leaves the previous lane serving.
        Lanes.build!(fulltext, Lanes::CJK) do |schema|
          fulltext.run(create_cjk_sql(schema))
          fulltext.create_table(Lanes.qualified(Lanes::CJK, CJK_SCOPE_TABLE)) do
            String :slug, null: false
          end

          count = 0
          fulltext.transaction do
            fulltext[CJK_SCOPE_TABLE].multi_insert(cjk_slugs.map { |slug| { slug: slug } })
            count = insert_cjk_batches(fulltext, cjk_passages(catalog, cjk_slugs), progress: progress)
          end
          count
        end
      end

      # == The cjk ARRIVAL append: a source flagged since the lane's build
      #
      # The rebuild cadence above leaves a source flagged `cjk_index: true`
      # AFTER the lane was last built outside the lane's built scope — its
      # Han text answers no substring search until the next whole-lane
      # rebuild (the last whole build: 2,200 s). The slice refresh closes
      # that gap for the ONE source: its live passages are appended to the
      # standing lane (the same announced, batch-ticked linear insert the
      # build uses — no delete, so no tombstones) and its scope row is
      # written, both inside ONE transaction on the lane file. Bounded by
      # that source's rows; it fires once per newly flagged source (once in
      # scope, the rebuild cadence owns it again), so it is an ARRIVAL
      # event, declared as such (Store::IndexCostClasses "cjk_append").
      #
      # Crash honesty: the scope row and the rows live in the same lane
      # file, written by the same transaction, so a death anywhere before
      # COMMIT rolls back both (a raise: Sequel's rollback; a kill: SQLite
      # discards the uncommitted WAL frames at the next open). The source
      # is then exactly as before — absent from the scope with no rows —
      # and `index doctor` reads it as "flagged but absent from the built
      # scope", naming `bin/nabu index refresh SLUG`, which redoes it.
      #
      # The price: the latest recorded append's own rate when one exists,
      # else the whole lane build (the rebuild's corpus "cjk" stage) over
      # the lane's OWN row count (its fts5 averages record — O(1)), so a
      # corpus-denominated row never under-prices it. Past the inline
      # budget an unattended sync HOLDS it under the shadow's rule
      # (ShadowHeld note) — the decision rides the same gate.
      CjkAppend = Data.define(:slug, :rows, :estimate) do
        def path = :cjk_append
        def written = rows
        def deleted = 0
        def seconds = estimate&.seconds

        def basis
          return "UNPRICED — no cjk lane timing in the ledger" if seconds.nil?

          "ledger: last run #{Nabu::Eta.format_seconds(estimate.basis_seconds)} over " \
            "#{Nabu::Eta.commas(estimate.basis_rows)} rows; scaled for #{Nabu::Eta.commas(rows)}"
        end
      end

      # The inline budget an append is held past (IndexPreflight::BUDGET_SECONDS
      # — the proportionality law's ~15-minute line; the suite pins the two equal).
      CJK_APPEND_BUDGET_SECONDS = 15 * 60

      # The append the refresh of +slug+ owes the lane (class note), or nil:
      # not flagged, already in the built scope, or no lane at all (an
      # absent lane is a build's job — `index doctor` says ABSENT).
      def cjk_append_plan(catalog, fulltext, slug, cjk_slugs, ledger)
        return nil unless Array(cjk_slugs).include?(slug)
        return nil unless fulltext.table_exists?(CJK_TABLE) && fulltext.table_exists?(CJK_SCOPE_TABLE)
        return nil unless fulltext[CJK_SCOPE_TABLE].where(slug: slug).empty?

        rows, = source_live_stats(catalog, slug)
        CjkAppend.new(slug: slug, rows: rows, estimate: cjk_append_estimate(ledger, fulltext, rows))
      end

      # The append's estimate (class note), nil without a ledger or a row.
      def cjk_append_estimate(ledger, fulltext, rows)
        return nil if ledger.nil?

        basis = StageTimings.largest(ledger, kind: "sync", stage: "cjk_append") || cjk_build_basis(ledger, fulltext)
        return nil if basis.nil?

        Nabu::Eta::Estimate.new(seconds: basis[:seconds] * rows / basis[:rows].to_f, basis_seconds: basis[:seconds],
                                basis_rows: basis[:rows], scaled_rows: rows)
      end

      def cjk_build_basis(ledger, fulltext)
        last = StageTimings.last(ledger, kind: "rebuild", scope: "corpus", stage: "cjk") or return nil
        lane_rows = FtsStructure.total_rows(fulltext, CJK_TABLE)
        rows = lane_rows&.positive? ? lane_rows : last[:rows]
        rows&.positive? ? { seconds: last[:seconds], rows: rows } : nil
      end

      # The announcement: the row count BEFORE the first insert.
      def cjk_append_line(plan)
        "cjk bigram lane: appending #{plan.slug} — #{Nabu::Eta.commas(plan.rows)} live passages (flagged, absent " \
          "from the lane's built scope): this source's rows only, no lane rebuild"
      end

      # The append itself (class note): scope row + rows, one transaction.
      # Returns the lane rows landed (runless passages index nothing).
      def append_cjk_source!(catalog:, fulltext:, slug:, progress: nil)
        fulltext.transaction do
          fulltext[CJK_SCOPE_TABLE].insert(slug: slug)
          insert_cjk_batches(fulltext, cjk_passages(catalog, [slug]), progress: progress)
        end
      end

      # The trigram slice: refresh when the source is flagged now, drop its
      # rows (and scope row) when the last build indexed it but the flag is
      # gone, and stay entirely hands-off otherwise (class note on
      # refresh_source!).
      def refresh_trigram_slice(catalog, fulltext, slug, fuzzy_slugs, ids)
        fuzzy = fuzzy_slugs.include?(slug)
        in_scope = !fulltext[TRIGRAM_SCOPE_TABLE].where(slug: slug).empty?
        return unless fuzzy || in_scope

        delete_fts_rows(fulltext, TRIGRAM_TABLE, ids) if in_scope
        if fuzzy
          fulltext[TRIGRAM_SCOPE_TABLE].insert(slug: slug) unless in_scope
          trigram_passages(catalog, [slug]).each_slice(BATCH_SIZE) do |batch|
            fulltext[TRIGRAM_TABLE].multi_insert(batch.map { |row| index_row(row) })
          end
        else
          fulltext[TRIGRAM_SCOPE_TABLE].where(slug: slug).delete
        end
      end

      # The trigram lane at the delta grain (P112-1): changed rowids out,
      # upserted rows in — provided the flag and the scope row AGREE. On
      # config drift (newly flagged / de-flagged since the last build) the
      # lane's membership changes wholesale, so it delegates to the slice
      # routine with the full key set — the rare path pays the full fetch.
      def refresh_trigram_delta(catalog, fulltext, slug, fuzzy_slugs, delta)
        fuzzy = fuzzy_slugs.include?(slug)
        in_scope = !fulltext[TRIGRAM_SCOPE_TABLE].where(slug: slug).empty?
        return unless fuzzy || in_scope

        unless fuzzy && in_scope
          source_id = catalog[:sources].where(slug: slug).get(:id)
          ids, = source_passage_keys(catalog, source_id)
          return refresh_trigram_slice(catalog, fulltext, slug, fuzzy_slugs, ids)
        end

        delete_fts_rows(fulltext, TRIGRAM_TABLE, delta.changed_ids)
        ids_scoped(trigram_passages(catalog, [slug]), delta.upserted_ids).each_slice(BATCH_SIZE) do |batch|
          fulltext[TRIGRAM_TABLE].multi_insert(batch.map { |row| index_row(row) })
        end
      end

      # == The cjk lane at the delta grain
      #
      # The rebuild cadence above kept every sync's change out of the lane
      # until the next rebuild — a revised passage's text, and a passage
      # whose LANGUAGE alone moved (the lane's language column is minted
      # from the passage's language at write time, so a restaged passage
      # went on answering under its old language: MEASURED 2026-12-30, the
      # 71 hyangchal lines of the Samguk yusa, moved lzh → oko by a
      # parse-only sync, found under --lang lzh and missed under --lang oko
      # by every mid-run substring). The stalls the cadence was ruled
      # against were WHOLE-SLICE rewrites (2 × 3.77M statements); a load
      # delta of a few thousand rows deletes and re-inserts exactly its own
      # rowids — tombstones proportional to the churn, under the same merge
      # governor as the main table. So a sync whose delta fits
      # CJK_DELTA_ROW_BUDGET writes its rows here, for a source in the
      # lane's built scope and still flagged; a larger delta, the
      # whole-slice grain and a heal keep the rebuild cadence (announced
      # when a delta is left behind). The incremental rebuild switches the
      # inline write off (+cjk_append+ false): its own lane refresh owns it.
      CJK_DELTA_ROW_BUDGET = 10_000

      # :write when the run writes its delta into the lane, :over when the
      # delta is left to the next rebuild, nil when the lane is not this
      # run's business (no delta, unflagged, absent from the built scope —
      # the arrival append's case — or no lane at all).
      def cjk_delta_decision(fulltext, slug, cjk_slugs, delta, budget:)
        return nil if delta.nil? || !Array(cjk_slugs).include?(slug)
        return nil unless fulltext.table_exists?(CJK_TABLE) && fulltext.table_exists?(CJK_SCOPE_TABLE)
        return nil if fulltext[CJK_SCOPE_TABLE].where(slug: slug).empty?

        delta.size > budget ? :over : :write
      end

      def cjk_delta_over_line(slug, rows, budget)
        "cjk bigram lane: #{slug} — #{Nabu::Eta.commas(rows)} changed rows over the " \
          "#{Nabu::Eta.commas(budget)}-row inline budget — left to the next rebuild"
      end

      # The delta write: the changed rowids out (runless or never-indexed
      # rows delete nothing), the upserted live rows back in with their
      # CURRENT language and text. Returns the lane rows written.
      def refresh_cjk_delta(catalog, fulltext, slug, delta, progress: nil, ledger: nil)
        delete_fts_rows_by_rowid(fulltext, CJK_TABLE, delta.changed_ids, progress: progress, ledger: ledger)
        ids_scoped(cjk_passages(catalog, [slug]), delta.upserted_ids).each_slice(BATCH_SIZE).sum do |batch|
          landed = batch.filter_map { |row| cjk_row(row) }
          fulltext[CJK_TABLE].multi_insert(landed)
          landed.size
        end
      end

      # The rebuild-time CJK insert loop, governed and TICKED per full
      # batch (P105-5d — the 2026-11-11 stall ran the lane's writes over
      # millions of rows without a line of output). Returns the number of
      # rows landed (runless rows index nothing).
      def insert_cjk_batches(fulltext, rows, progress: nil, batch_size: BATCH_SIZE)
        governor = fts_governor(fulltext, CJK_TABLE, progress: progress)
        count = 0
        rows.each_slice(batch_size) do |batch|
          landed = batch.filter_map { |row| cjk_row(row) }
          fulltext[CJK_TABLE].multi_insert(landed)
          count += landed.size
          progress&.load_tick(count, 0) if batch.size == batch_size
          governor&.tick!
        end
        count
      end

      # The CJK pass's slice of live_passages: the trigram_passages shape
      # plus language and slug (both sentinel columns ride every row).
      def cjk_passages(catalog, slugs)
        return [] if slugs.empty?

        catalog[:passages]
          .join(:documents, id: Sequel[:passages][:document_id])
          .join(:sources, id: Sequel[:documents][:source_id])
          .where(Sequel[:passages][:withdrawn] => false, Sequel[:documents][:withdrawn] => false)
          .where(Sequel[:sources][:slug] => slugs)
          .select(
            Sequel[:passages][:text_search].as(:text_normalized),
            Sequel[:passages][:id].as(:passage_id),
            Sequel[:passages][:language],
            Sequel[:sources][:slug].as(:source_slug)
          )
      end

      # One passage's CJK-lane row, or nil when its text carries no run.
      def cjk_row(row)
        cjk = CjkBigrams.index_text(row.fetch(:text_normalized))
        return nil unless cjk

        { rowid: row.fetch(:passage_id), cjk: cjk,
          language: language_token(row[:language]),
          source: source_token(row.fetch(:source_slug)) }
      end
    end
  end
end
