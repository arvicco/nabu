# frozen_string_literal: true

# Nabu::Store::Indexer — the row-sha sidecar and the exact heal diff.
# A partial of lib/nabu/store/indexer.rb, which loads it.
module Nabu
  module Store
    module Indexer
      module_function

      # -- the row-sha sidecar (ROW_SHAS_TABLE note) ---------------------------

      # Bare at rebuild (+indexed: false+ — index_row_shas builds the
      # source_id B-tree in one pass after the streaming insert, the lemma
      # table's P36-2 trick); indexed at once when a full-slice rewrite
      # brings it to an older file. Idempotent.
      def create_row_shas_table(fulltext, indexed: true)
        return if fulltext.table_exists?(ROW_SHAS_TABLE)

        fulltext.create_table(ROW_SHAS_TABLE) do
          Integer :rowid, primary_key: true # = passages.id, the FTS rowid convention
          Integer :source_id, null: false
          File :sha, null: false # the first 8 bytes of the catalog content_sha256
        end
        index_row_shas(fulltext) if indexed
      end

      def index_row_shas(fulltext)
        fulltext.add_index(ROW_SHAS_TABLE, :source_id, if_not_exists: true)
      end

      # The sidecar grain: the catalog's hex sha → its first 8 bytes.
      def row_sha(hex)
        Sequel.blob([hex.to_s[0, 16]].pack("H*"))
      end

      # Upsert one insert batch's shas (the batch's LAST statement).
      def write_row_shas(fulltext, batch)
        fulltext[ROW_SHAS_TABLE].insert_conflict(:replace).multi_insert(
          batch.map do |row|
            { rowid: row.fetch(:passage_id), source_id: row.fetch(:source_id),
              sha: row_sha(row.fetch(:content_sha256)) }
          end
        )
      end

      # Clear the doomed rows' shas — the FIRST destructive write of a
      # slice/delta/heal pass. No-op on a fulltext without the sidecar.
      def delete_row_shas(fulltext, ids)
        return unless fulltext.table_exists?(ROW_SHAS_TABLE)

        delete_rowid_slices(fulltext, ROW_SHAS_TABLE, ids)
      end

      # The exact heal's sets: +changed_ids+/+changed_urns+ — every row
      # to clear from the fts+lemma grain; +upserted_ids+ — the live ones
      # among them, to re-derive; +slice_ids+/+slice_urns+ — the source's
      # whole key set, for the lanes that keep their whole-slice heal.
      # +upserted_urns+ — the urns of +upserted_ids+; +recorded_changed+ —
      # how many changed ids the sidecar records (the index holds them);
      # +landed_ids+ — live, unrecorded ids the index nonetheless holds
      # (probed on the sidecar-diff grain only, else empty). The last three
      # serve the sidecar delta; the heal never reads them.
      HealDiff = Data.define(:changed_ids, :changed_urns, :upserted_ids, :slice_ids, :slice_urns, :upserted_urns,
                             :recorded_changed, :landed_ids)

      # Diff the catalog's live (id, sha8) set for +source_id+ against the
      # sidecar's, or nil when the sidecar cannot answer (absent table,
      # legacy shape, or no rows for this source — the full-slice heal).
      # One ordered catalog pass merge-walks the sidecar slice, held as a
      # sorted id array + one packed byte string (16 bytes a row, never a
      # Hash of millions of strings). A row drifts when it is live but
      # unrecorded or recorded under another sha, or recorded but no longer
      # live. The one case the sidecar cannot see — a crashed run inserted a
      # row that a LATER load withdrew before this heal, leaving it neither
      # live nor recorded — is closed by probing the source's unrecorded
      # non-live ids against the index itself (rowid lookups, reads only).
      # +slice: false+ (the sidecar delta) skips collecting the source's whole
      # key set — the delta grain never reads it, and at millions of rows
      # it is the walk's one O(source) allocation — and probes for
      # +landed_ids+ (sidecar_delta's note).
      def exact_heal_diff(catalog, fulltext, source_id, slice: true)
        return nil unless fts_contentless?(fulltext) && fulltext.table_exists?(ROW_SHAS_TABLE)

        recorded = fulltext[ROW_SHAS_TABLE].where(source_id: source_id).order(:rowid)
        return nil if recorded.empty?

        recorded_ids = []
        recorded_shas = +"".b
        recorded.select(:rowid, :sha).each do |row|
          recorded_ids << row[:rowid]
          recorded_shas << row[:sha].to_s.b
        end
        walk_heal_diff(catalog, fulltext, source_id, recorded_ids, recorded_shas, slice: slice)
      end

      def walk_heal_diff(catalog, fulltext, source_id, recorded_ids, recorded_shas, slice: true)
        changed = Set.new
        changed_urns = []
        upserted = Set.new
        upserted_urns = []
        slice_ids = Set.new
        slice_urns = []
        unseen = [] # [id, urn] of non-live, unrecorded rows — probed below
        suspects = [] # [id, urn] of live, unrecorded rows below the recorded tail (sidecar_delta note)
        recorded_changed = 0
        cursor = 0
        source_passage_states(catalog, source_id).each do |row|
          id = row.fetch(:passage_id)
          if slice
            slice_ids << id
            slice_urns << row.fetch(:urn)
          end
          while cursor < recorded_ids.size && recorded_ids[cursor] < id
            changed << recorded_ids[cursor] # recorded, but no longer the source's row at all
            recorded_changed += 1
            cursor += 1
          end
          sha = nil
          if cursor < recorded_ids.size && recorded_ids[cursor] == id
            sha = recorded_shas.byteslice(cursor * 8, 8)
            cursor += 1
          end
          live = !row.fetch(:passage_withdrawn) && !row.fetch(:document_withdrawn)
          current = (row_sha(row.fetch(:content_sha256)).b if live)
          next if current == sha && !current.nil?

          if current.nil? && sha.nil?
            unseen << [id, row.fetch(:urn)]
            next
          end
          changed << id
          changed_urns << row.fetch(:urn)
          recorded_changed += 1 unless sha.nil?
          next unless live

          upserted << id
          upserted_urns << row.fetch(:urn)
          suspects << [id, row.fetch(:urn)] if !slice && sha.nil? && !recorded_ids.empty? && id < recorded_ids.last
        end
        changed.merge(recorded_ids[cursor..])
        recorded_changed += recorded_ids.size - cursor
        indexed_unseen(fulltext, unseen).each do |id, urn|
          changed << id
          changed_urns << urn
        end
        HealDiff.new(changed_ids: changed, changed_urns: changed_urns, upserted_ids: upserted,
                     slice_ids: slice_ids, slice_urns: slice_urns, upserted_urns: upserted_urns,
                     recorded_changed: recorded_changed, landed_ids: indexed_unseen(fulltext, suspects).map(&:first))
      end

      # == The sidecar delta — the diff grain for a refresh with no load delta
      #
      # A refresh that holds no usable load delta (the deferred `index
      # refresh`, a load whose delta overflowed IndexDelta::CAP) used to
      # rewrite the source's WHOLE slice: every row the source already had
      # was deleted and re-inserted, so a load that only ADDED documents
      # doomed all the unchanged ones too (MEASURED 2026-12-08: a +21,242-
      # volume wellcome load deleted 1,130,632 unchanged rows, passed
      # REWRITE_CEILING and rebuilt the whole 144M-row index as a shadow —
      # 75 minutes for what is a tail append). The row-sha sidecar already
      # records what the index holds per row, so the exact heal diff above
      # answers the same question outside a crash: the rows whose catalog
      # state moved against it. This turns that diff into an uncapped
      # IndexDelta, so the refresh runs the delta grain on every lane — an
      # add-only load appends, a revision rewrites only its own rows.
      #
      # nil when the sidecar cannot answer for +source_id+ (exact_heal_diff
      # nil: no sidecar, the legacy shape, no rows recorded for it) — the
      # caller keeps the whole-slice rewrite.
      #
      # +doomed+ is the rows the index holds among the delta's ids — the
      # write-path classifier's "deleted" (fts_write_counts): the changed
      # ids the sidecar records, plus +landed+. Outside a pending marker
      # (a pending slice heals instead) the sidecar is never behind a run
      # that finished, so the only unrecorded rows the index can hold are a
      # slice indexed before the sidecar existed and since topped up by
      # delta writes — rows with ids BELOW the recorded tail (ids only
      # grow). Those live unrecorded ids, and only those, are probed against
      # the index; the rows the index holds among them (+landed+) count as
      # deleted, so the run deletes before it appends and never indexes a
      # rowid twice. An add-only load's new ids sit above the tail: no
      # probe at all. Their OLD char-postings contribution is unknowable,
      # so a non-empty +landed+ flags the source's postings stale
      # (refresh_source!), never a silent double count.
      #
      # What the sha cannot see — registry postures (a source's lemma tier,
      # its fuzzy-lane flag) and index derivation code — is not in the
      # diff; a re-derivation after such a change is the whole-slice
      # refresh's (`index refresh --whole-slice`) or the rebuild's.
      SidecarDiff = Data.define(:delta, :doomed, :landed)

      def sidecar_delta(catalog, fulltext, source_id)
        diff = exact_heal_diff(catalog, fulltext, source_id, slice: false) or return nil

        removed = diff.changed_ids - diff.upserted_ids
        delta = IndexDelta.exact(upserted_ids: diff.upserted_ids, removed_ids: removed,
                                 upserted_urns: diff.upserted_urns,
                                 removed_urns: diff.changed_urns - diff.upserted_urns)
        SidecarDiff.new(delta: delta, doomed: diff.recorded_changed + diff.landed_ids.size, landed: diff.landed_ids)
      end

      # == The document grain — `index refresh SLUG --document URN`
      #
      # An exact delta over the named documents' passages, whatever the
      # sidecar says: every live passage upserted, every withdrawn one
      # (or every passage of a withdrawn document) removed. The repair for
      # a lane that missed a change the main index already holds — the
      # sidecar records the current sha, so neither a re-load nor the
      # sidecar diff would name those rows again (MEASURED 2026-12-30: the
      # cjk bigram lane, written before it took the delta grain, kept 71
      # restaged Samguk yusa lines under their old language). Cost: the
      # documents' own passages, read through the (document_id) index.
      # Raises Nabu::Error for an unknown urn or another source's document.
      def document_delta(catalog, source_id, document_urns)
        urns = document_urns.uniq
        docs = catalog[:documents].where(urn: urns).select_hash(:urn, %i[id source_id withdrawn])
        missing = urns - docs.keys
        raise Nabu::Error, "no document #{missing.first} in the catalog" unless missing.empty?

        foreign = docs.find { |_urn, (_id, owner, _withdrawn)| owner != source_id }
        raise Nabu::Error, "#{foreign.first} is not a document of this source" if foreign

        withdrawn_docs = docs.values.select(&:last).to_set(&:first)
        sets = { upserted_ids: [], removed_ids: [], upserted_urns: [], removed_urns: [] }
        catalog[:passages].where(document_id: docs.values.map(&:first)).order(:id)
                          .select_map(%i[id urn withdrawn document_id]).each do |id, urn, withdrawn, document_id|
          side = withdrawn || withdrawn_docs.include?(document_id) ? :removed : :upserted
          sets[:"#{side}_ids"] << id
          sets[:"#{side}_urns"] << urn
        end
        IndexDelta.exact(**sets)
      end

      # Which of the [id, urn] pairs the index still holds (rowid lookups —
      # the slice_behind? read, batched).
      def indexed_unseen(fulltext, pairs)
        pairs.each_slice(BATCH_SIZE).flat_map do |batch|
          present = fulltext[TABLE].where(rowid: batch.map(&:first)).select_map(Sequel.lit("rowid")).to_set
          batch.select { |pair| present.include?(pair.first) }
        end
      end

      # Every passage of the source (withdrawn included — the
      # source_passage_keys scope) with its liveness and sha, in id order.
      def source_passage_states(catalog, source_id)
        catalog[:passages]
          .join(:documents, id: Sequel[:passages][:document_id])
          .where(Sequel[:documents][:source_id] => source_id)
          .order(Sequel[:passages][:id])
          .select(Sequel[:passages][:id].as(:passage_id), Sequel[:passages][:urn],
                  Sequel[:passages][:content_sha256],
                  Sequel[:passages][:withdrawn].as(:passage_withdrawn),
                  Sequel[:documents][:withdrawn].as(:document_withdrawn))
      end

      # Whether any of the slice's passages carries lemma rows — bounded
      # passage_id IN probes, stopping at the first hit.
      def source_lemma_rows?(fulltext, ids:)
        ids.to_a.each_slice(BATCH_SIZE).any? do |batch|
          !fulltext[LEMMA_TABLE].where(passage_id: batch).empty?
        end
      end

      # The contentless shape's delete (P93-1): rowid IS the catalog
      # passage id, so the source's rows delete by key — no streaming scan
      # at all (the legacy path below pays a full-table pass per sync).
      # contentless_delete=1 makes these real deletions. Returns the
      # number of rows deleted.
      # Governed tables tick the merge governor per batch: contentless
      # deletes write tombstones and flush segments like inserts do.
      def delete_fts_rows_by_rowid(fulltext, table, ids, progress: nil, ledger: nil)
        governor = fts_governor(fulltext, table, progress: progress, ledger: ledger)
        ids.to_a.each_slice(BATCH_SIZE).sum do |batch|
          deleted = fulltext[table].where(rowid: batch).delete
          governor&.tick!
          deleted
        end
      end

      # Delete the source's rows from a LEGACY contentful FTS5 table: one
      # streaming scan collects the rowids whose passage_id is in +ids+
      # (passage_id is UNINDEXED — per-batch IN deletes would each rescan
      # the table), then targeted rowid deletes. Returns the number of
      # rows deleted. (The trigram table still uses this shape.)
      def delete_fts_rows(fulltext, table, ids)
        return 0 if ids.empty?

        doomed = []
        fulltext[table].select(:rowid, :passage_id).each do |row|
          doomed << row.fetch(:rowid) if ids.include?(row.fetch(:passage_id))
        end
        doomed.each_slice(BATCH_SIZE) { |batch| fulltext[table].where(rowid: batch).delete }
        doomed.size
      end

      # Delete the source's lemma rows by passage_id (B-tree indexed — no
      # scan). Returns the number of rows deleted. A retired v1 table
      # refuses here, before the slice's first lemma write.
      def delete_source_lemma_rows(fulltext, ids:)
        require_v2_lemmas!(fulltext)
        ids.to_a.each_slice(BATCH_SIZE).sum do |batch|
          fulltext[LEMMA_TABLE].where(passage_id: batch).delete
        end
      end
    end
  end
end
