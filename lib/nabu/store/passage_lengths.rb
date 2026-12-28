# frozen_string_literal: true

module Nabu
  module Store
    # Passages of extreme length. One chronicle was filed as a single
    # passage of 999,511 characters, and a frequent word in it made a
    # plain search build its snippet for minutes; nothing bounded a
    # passage's length at load or at render. Two readers of one threshold:
    #
    # - .census — read-only, over the live catalogue: how many passages
    #   reach the threshold, per source, and the longest of them by urn
    #   (`rake "passages:lengths[threshold]"`, Ops::PassageLengthCensus).
    # - .oversized — the loader's guard: a passage over the threshold is
    #   NAMED in the run's findings (kind "oversized"), never cut — the
    #   text is canonical; the remedy is the adapter reading the edition's
    #   own divisions.
    #
    # The census filters on octet_length (SQLite reads a text's byte length
    # from the record header without loading it, so the whole catalogue is
    # one pass over its b-tree pages, about three minutes on 167 million
    # passages) and counts characters only for the rows that pass: a text
    # of N characters holds at least N bytes, so nothing is missed.
    module PassageLengths
      # const: the length, in characters, from which a passage is reported
      # — about forty printed pages; a reader's snippet and a frequent word
      # in such a passage are what the bound protects.
      THRESHOLD = 100_000
      # const: the longest passages a census lists by urn
      TOP = 20

      Long = Data.define(:urn, :source, :characters)
      Count = Data.define(:source, :passages, :longest)
      Census = Data.define(:threshold, :per_source, :longest) do
        def total = per_source.sum(&:passages)
      end

      module_function

      # The census of live passages of +threshold+ characters or more:
      # Census#per_source (Count rows, most passages first) and
      # Census#longest (the +top+ longest, longest first).
      def census(db, threshold: THRESHOLD, top: TOP)
        rows = candidates(db, threshold).select { |row| row[:characters] >= threshold }
        sources = sources_of(db, rows.map { |row| row[:document_id] }.uniq)
        longs = rows.filter_map do |row|
          slug = sources[row[:document_id]] or next
          Long.new(urn: row[:urn], source: slug, characters: row[:characters])
        end
        per_source = longs.group_by(&:source).map do |slug, group|
          Count.new(source: slug, passages: group.size, longest: group.map(&:characters).max)
        end
        Census.new(threshold: threshold,
                   per_source: per_source.sort_by { |count| [-count.passages, count.source] },
                   longest: longs.sort_by { |long| [-long.characters, long.urn] }.first(top))
      end

      # The characters of +passage+ (a Nabu::Passage) when it reaches
      # +threshold+, else nil. The byte size bounds it first, so a short
      # passage costs nothing.
      def oversized(passage, threshold: THRESHOLD)
        text = passage.text
        return nil if text.bytesize < threshold

        length = text.length
        length >= threshold ? length : nil
      end

      # Live passages whose byte length reaches +threshold+, with their
      # character length — the passages table alone, so the scan never
      # walks the documents index row by row.
      def candidates(db, threshold)
        text = Sequel[:passages][:text]
        db[:passages]
          .where(Sequel.function(:octet_length, text) >= threshold)
          .where(Sequel[:passages][:withdrawn] => false)
          .select(:urn, :document_id, Sequel.function(:length, text).as(:characters))
          .all
      end

      # document id => source slug, for the live documents among +ids+.
      def sources_of(db, ids)
        ids.each_slice(500).flat_map do |slice|
          db[:documents].join(:sources, id: :source_id)
                        .where(Sequel[:documents][:id] => slice, Sequel[:documents][:withdrawn] => false)
                        .select_map([Sequel[:documents][:id], Sequel[:sources][:slug]])
        end.to_h
      end
    end
  end
end
