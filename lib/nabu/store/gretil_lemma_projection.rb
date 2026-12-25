# frozen_string_literal: true

require_relative "../normalize"
require_relative "../adapters/gretil_lemma_layer"

module Nabu
  module Store
    # The GRETIL lemma layer's projection (Store::LemmaLayers registers it):
    # Oliver Hellwig's automatic lemmas (gretil-lemmas, a module minting no
    # documents) laid on the held gretil passages of the same works.
    #
    # == The join
    #
    # A lemma file's stem is the held document's id (sa_AGgirasasmRti →
    # urn:nabu:gretil:sa_AGgirasasmRti); a stem with no live held document
    # is counted (unheld) and lays nothing. Within a work the paired text
    # lines (Adapters::GretilLemmaLayer) are LOCATED in the held text: the
    # document's passages, folded alike (GretilLemmaLayer.locate_fold —
    # citations, spacing, daṇḍas and apostrophes dropped), are read as one
    # stream, and each line must occur in it at or after the end of the
    # line before — verbatim, or (a line of two ANCHORs or more) as a
    # stretch opening and closing with the line's own first and last
    # ANCHOR letters and at most SLACK times its length (the held TEI keeps
    # small insertions the reformatted line lacks). Upstream reformatted
    # the text (notes removed, commentary separated from its mūla), so the
    # held stream carries text the lemma file lacks and the search steps
    # over it — but a line shorter than SHORT bytes may step over at most
    # REACH times its own length, and an anchored match at most NEAR bytes
    # (a short line — "iti", "katham" — found far ahead is a chance hit,
    # not its place; lengths in UTF-8 bytes, the unit the search counts
    # in). A line lands on the held passage it lies wholly inside; a line
    # that is unconfirmed by the pairing, not found, or straddles two
    # passages lands no rows and is counted. This is the layer's parity
    # check: no surface forms exist to compare token by token, so the unit
    # compared is the line's text.
    #
    # Census against the live gretil catalog (2026-12-25, upstream
    # 8aeed5a1): 246 of 254 lemma files name a held document (8 name a
    # mūla Hellwig split out of a held commentary file — unheld, skipped);
    # 754,917 text lines, 640,330 landed (84.8%), 5,583,953 of 6,633,333
    # paired lemma tokens (84.2%) on 165,551 passages. What fails is edition
    # difference, not the method: a held document shorter than upstream's
    # (brahmapurāṇa: 16 passages), or another recension (the
    # Mokṣopāyaṭīkā).
    #
    # == The rows
    #
    # One row per folded lemma per passage, tier silver; surface_forms is
    # empty (upstream gives lemmas without the words that bear them);
    # tokens counts the lemma's occurrences in the landed lines. Upstream's
    # "v" flag (lemma in the DCS vocabulary) does not reach the index.
    module GretilLemmaProjection
      SHORT = 40
      REACH = 40
      NEAR = 6_000
      ANCHOR = 16
      SLACK = 1.2

      # What one work's join did.
      Join = Data.define(:landed, :unconfirmed, :missing, :straddling)

      module_function

      # Lay the layer on the target's live passages (only +ids+ when given:
      # a slice refresh). Returns a LemmaLayers::Result: passages that
      # gained rows, rows written, and the units that landed nothing
      # (mismatched: unconfirmed + not found + straddling).
      def apply_layer!(catalog, fulltext, layer, source_id, target_id, ids)
        reader = Adapters::GretilLemmaLayer.new(layer.dir)
        documents = held_documents(catalog, layer, target_id, ids)
        wanted = ids&.to_set
        fold = Hash.new { |memo, lemma| memo[lemma] = Normalize.search_form(lemma, language: layer.language) }
        counts = Hash.new(0)
        reader.stems.each do |stem|
          document_id = documents[stem] or next
          passages = held_passages(catalog, document_id)
          landed, join = locate(reader.work(stem), passages)
          counts[:mismatched] += join.unconfirmed + join.missing + join.straddling
          rows = rows_for(landed, passages, wanted, source_id: source_id, fold: fold)
          counts[:passages] += rows.map { |row| row[:passage_id] }.uniq.size
          counts[:rows] += LemmaLayers.insert_rows!(fulltext, rows)
        end
        LemmaLayers::Result.new(passages: counts[:passages], rows: counts[:rows], mismatched: counts[:mismatched],
                                gold_items: 0)
      end

      # [[passage index, unit], …] for the units that land, and the Join
      # census. +passages+: the held passages in order, each { text: }.
      def locate(work, passages)
        stream = +""
        starts = passages.map do |passage|
          start = stream.bytesize
          stream << Adapters::GretilLemmaLayer.locate_fold(passage.fetch(:text))
          start
        end
        counts = Hash.new(0)
        cursor = 0
        landed = work.units.filter_map do |unit|
          verdict, first = place(unit, stream, starts, cursor)
          counts[verdict] += 1
          next unless %i[landed straddling].include?(verdict)

          cursor = first.last
          [first.first, unit] if verdict == :landed
        end
        [landed, Join.new(landed: counts[:landed], unconfirmed: counts[:unconfirmed], missing: counts[:missing],
                          straddling: counts[:straddling])]
      end

      # [verdict, [passage index, cursor after the line]] for one unit.
      def place(unit, stream, starts, cursor)
        return [:unconfirmed, nil] unless unit.confirmed

        line = Adapters::GretilLemmaLayer.locate_fold(unit.text)
        found, after = exact(line, stream, cursor) || anchored(line, stream, cursor)
        return [:missing, nil] if found.nil?

        first = passage_at(starts, found)
        [first == passage_at(starts, after - 1) ? :landed : :straddling, [first, after]]
      end

      # [start, end] of +line+ verbatim at or after +cursor+, or nil.
      def exact(line, stream, cursor)
        return nil if line.empty?

        found = stream.byteindex(line, cursor) or return nil
        return nil if line.bytesize < SHORT && found - cursor > line.bytesize * REACH

        [found, found + line.bytesize]
      end

      # [start, end] of a held stretch that opens with the line's first
      # ANCHOR letters, closes with its last ANCHOR, and is at most SLACK
      # longer than the line — the held TEI keeps small insertions the
      # reformatted line lacks (a reference tag, a sigil) — or nil. Lines
      # under two anchors long are matched verbatim only.
      def anchored(line, stream, cursor)
        return nil if line.length < 2 * ANCHOR

        head = line[0, ANCHOR]
        tail = line[-ANCHOR..]
        found = stream.byteindex(head, cursor) or return nil
        return nil if found - cursor > NEAR

        span = stream.byteslice(found, (line.bytesize * SLACK).ceil)
        close = span.byteindex(tail, head.bytesize) or return nil
        [found, found + close + tail.bytesize]
      end

      # The index of the passage whose folded text holds stream offset +at+.
      def passage_at(starts, at)
        (starts.bsearch_index { |start| start > at } || starts.size) - 1
      end

      # { stem => document id } — the target's live documents (only those
      # holding a passage of +ids+, when given).
      def held_documents(catalog, layer, target_id, ids)
        prefix = "urn:nabu:#{layer.target}:"
        scope = catalog[:documents].where(source_id: target_id, withdrawn: false)
        scope = scope.where(id: catalog[:passages].where(id: ids.to_a).select(:document_id)) if ids
        scope.select_map(%i[id urn]).each_with_object({}) do |(id, urn), held|
          held[urn.delete_prefix(prefix)] = id if urn.start_with?(prefix)
        end
      end

      def held_passages(catalog, document_id)
        catalog[:passages].where(document_id: document_id, withdrawn: false).order(:sequence)
                          .select(:id, :text, :language).all
      end

      # One row per folded lemma per passage (+wanted+: the passage ids a
      # slice refresh re-lays, or nil for all).
      def rows_for(landed, passages, wanted, source_id:, fold:)
        grouped = {}
        landed.each do |index, unit|
          passage = passages.fetch(index)
          next if wanted && !wanted.include?(passage.fetch(:id))

          unit.lemmas.each do |lemma|
            folded = fold[lemma]
            next if folded.empty?

            entry = grouped[[passage.fetch(:id), folded]] ||= { raw: lemma, language: passage.fetch(:language),
                                                                tokens: 0 }
            entry[:tokens] += 1
          end
        end
        grouped.map do |(passage_id, folded), entry|
          { lemma_folded: folded, lemma_raw: entry[:raw], passage_id: passage_id, language: entry[:language],
            surface_forms: "", tier: SilverLemmaIndexer::TIER, tokens: entry[:tokens],
            LemmaLayers::COLUMN => source_id }
        end
      end

      private_class_method :held_documents, :held_passages, :rows_for, :passage_at, :place, :exact, :anchored
    end
  end
end
