# frozen_string_literal: true

require "json"
require_relative "../store/links_journal_bulk"

module Nabu
  module Adapters
    # The corpus-masoreticum reference producer: each held Masorah note
    # linked to the held Leningrad verses (oshb) it speaks of, from the
    # targets the adapter put on the note's annotations — a pure function
    # of the loaded passages, superseding the prior run on every sync and
    # rebuild (the slug-scoped reference lane, architecture §15).
    #
    #   kind "masorah"    note → the verse the note is written on ("on":
    #                     the lemma's verses in the page's own Bible text,
    #                     or the Westminster fallback); the detail names
    #                     the note type, the lemma and the word index when
    #                     upstream gives one, and the audit's verdict.
    #   kind "reference"  note → every verse a reading of the note cites
    #                     ("cites": an Mm list's catchwords, an Mp's
    #                     "and once: …"); the detail names the reference as
    #                     written and the word index when matched.
    #
    # Both run from the note's passage urn to the verse urn, so `nabu links`
    # on a verse lists every manuscript's notes on it and the lists citing
    # it. A target urn the catalogue does not hold (a reference outside the
    # Leningrad numbering) still mints and is counted (+unheld+), never
    # dropped silently; a reference that is no verse ("Rashi on Deut
    # 26:14:3") mints nothing and is counted (+unresolved+).
    #
    # Lives under adapters/ (the lane-helper placement), so its edits dirty
    # only this source's stamp.
    class CorpusMasoreticumNotes
      PRODUCER = "corpus-masoreticum"
      NOTE_KIND = "masorah"
      CITE_KIND = "reference"
      CODE_VERSION = "corpus-masoreticum-notes/1 nabu/#{VERSION}".freeze
      WRITE_SLICE = 5_000

      Result = Data.define(:scope, :run_id, :edges_written, :edges_refreshed,
                           :superseded_runs, :superseded_edges, :notes, :unresolved, :unheld)

      def initialize(catalog:, journal:)
        @catalog = catalog
        @journal = journal
      end

      # The producer seam passes +workdir:+ too; the edges come from the
      # catalog, so it is not read.
      def run(slug, **_seam)
        edges, census = collect(slug)
        counts = { inserted: 0, refreshed: 0 }
        run_id = superseded = nil
        @journal.transaction do
          superseded = Store::LinksJournal.supersede!(@journal, producer: PRODUCER, scope: slug)
          run_id = Store::LinksJournal.record_run!(@journal, producer: PRODUCER, scope: slug,
                                                             params: { kinds: [NOTE_KIND, CITE_KIND] },
                                                             code_version: CODE_VERSION)
          edges.each do |kind, list|
            list.each_slice(WRITE_SLICE) do |slice|
              Store::LinksJournal.write_edges!(@journal, slice, kind: kind, run_id: run_id)
                                 .each { |key, value| counts[key] += value }
            end
          end
        end
        Result.new(scope: slug, run_id: run_id, edges_written: counts[:inserted], edges_refreshed: counts[:refreshed],
                   superseded_runs: superseded[0], superseded_edges: superseded[1], **census)
      end

      private

      def collect(slug)
        edges = { NOTE_KIND => [], CITE_KIND => [] }
        census = { notes: 0, unresolved: 0, unheld: 0 }
        note_rows(slug).each do |urn, json|
          census[:notes] += 1
          annotations = JSON.parse(json || "{}")
          resolved(annotations["on"], census).each do |verse, group|
            edges[NOTE_KIND] << [urn, verse, nil, note_detail(annotations, group)]
          end
          resolved(annotations["cites"], census).each do |verse, group|
            edges[CITE_KIND] << [urn, verse, nil, cite_detail(group)]
          end
        end
        census[:unheld] = unheld_count(edges.values.flatten(1).map { |edge| edge[1] })
        [edges, census]
      end

      # { verse urn => [targets] } in first-seen order — one edge per verse,
      # its word indexes merged; a target without a urn is counted.
      def resolved(targets, census)
        Array(targets).each_with_object({}) do |target, by_verse|
          if target["urn"]
            (by_verse[target["urn"]] ||= []) << target
          else
            census[:unresolved] += 1
          end
        end
      end

      def note_detail(annotations, group)
        [annotations["note_type"], annotations["lemma"], words(group), annotations["on_basis"]].compact.join(" · ")
      end

      def cite_detail(group) = ["cites #{group.first['ref']}", words(group)].compact.join(" · ")

      # "word 13" / "words 3, 7" (0-based, upstream's count), or nil.
      def words(group)
        found = group.filter_map { |target| target["word"] }.uniq
        return nil if found.empty?

        "#{found.size == 1 ? 'word' : 'words'} #{found.join(', ')}"
      end

      # The distinct target urns the catalogue holds no live passage for.
      def unheld_count(targets)
        wanted = targets.uniq
        held = wanted.each_slice(WRITE_SLICE).sum do |slice|
          @catalog[:passages].where(urn: slice, withdrawn: false).count
        end
        wanted.size - held
      end

      # [passage urn, annotations_json] of the source's live notes, urn order.
      def note_rows(slug)
        @catalog[:passages]
          .join(:documents, id: Sequel[:passages][:document_id])
          .join(:sources, id: Sequel[:documents][:source_id])
          .where(Sequel[:sources][:slug] => slug, Sequel[:documents][:withdrawn] => false,
                 Sequel[:passages][:withdrawn] => false)
          .order(Sequel[:passages][:urn])
          .select_map([Sequel[:passages][:urn], Sequel[:passages][:annotations_json]])
      end
    end
  end
end
