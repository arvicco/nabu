# frozen_string_literal: true

module Nabu
  module Ops
    # The yield record per acquisition segment, its printing half
    # (`rake coverage:yield`). The acquisition board (acquisition/plan.md)
    # keeps one table under a heading naming the "yield record": one line
    # per segment with its method and — filled at ship time — the slugs
    # that went live. This reads that table and the catalog's precompiled
    # per-source counts (source_stats live passages, dictionary_stats
    # entries; never a scan) and prints passages and entries per segment
    # and per method, so methods are compared from one table instead of
    # rebuilt from five boards.
    #
    # Table contract: a header row carrying a "Segment" column, a "Method"
    # column and a "Slugs live" column (other columns are the board's own);
    # slugs are separated by commas, spaces or backticks, "—" = none. A
    # slug the catalog does not know is named, never dropped. No board, no
    # such heading or no table: skipped.
    class SegmentYield
      PLAN = File.join("acquisition", "plan.md")
      HEADING = /\A#+ .*yield record/i
      SLUG = /\A[a-z0-9][a-z0-9-]*\z/

      Segment = Data.define(:segment, :approach, :slugs, :unknown, :passages, :entries)

      Report = Data.define(:skipped, :segments) do
        # {method => [passages, entries]}, board order.
        def methods
          segments.each_with_object({}) do |row, acc|
            sums = (acc[row.approach] ||= [0, 0])
            sums[0] += row.passages
            sums[1] += row.entries
          end
        end

        def render
          number = ->(value) { value.to_s.reverse.scan(/\d{1,3}/).join(",").reverse }
          lines = ["Yield per segment (live passages and dictionary entries of the slugs each made live):"]
          segments.each do |row|
            lines << "  #{row.segment} — #{row.approach}: #{number.call(row.passages)} passages, " \
                     "#{number.call(row.entries)} entries (#{row.slugs.size} slug(s))"
            lines << "    not in the catalog: #{row.unknown.join(', ')}" unless row.unknown.empty?
          end
          lines << "Yield per method:"
          methods.each do |method, (passages, entries)|
            lines << "  #{method}: #{number.call(passages)} passages, #{number.call(entries)} entries"
          end
          lines.join("\n")
        end
      end

      def initialize(boards_dir:, catalog:)
        @boards_dir = boards_dir
        @catalog = catalog
      end

      def run
        table = board_table
        return Report.new(skipped: true, segments: []) unless table

        header, *rows = table
        segment = header.index { |cell| cell.match?(/\Asegment\z/i) }
        method = header.index { |cell| cell.match?(/\Amethod\z/i) }
        slugs = header.index { |cell| cell.match?(/slugs live/i) }
        return Report.new(skipped: true, segments: []) unless segment && method && slugs

        Report.new(skipped: false, segments: rows.map { |row| segment_row(row[segment], row[method], row[slugs]) })
      end

      private

      def board_table
        path = File.join(@boards_dir, PLAN)
        return nil unless File.file?(path)

        lines = File.readlines(path, chomp: true, encoding: Encoding::UTF_8)
        start = lines.index { |line| line.match?(HEADING) } or return nil
        section = lines[(start + 1)..].take_while { |line| !line.match?(/\A#+ /) }
        table = section.drop_while { |line| !line.start_with?("|") }.take_while { |line| line.start_with?("|") }
        return nil if table.size < 2

        cells = ->(line) { line.strip.delete_prefix("|").delete_suffix("|").split("|", -1).map(&:strip) }
        [cells.call(table.first), *table.drop(2).map(&cells)]
      end

      def segment_row(segment, method, cell)
        slugs = cell.to_s.split(/[,;\s`]+/).grep(SLUG)
        known = slugs.select { |slug| source_ids.key?(slug) }
        ids = known.map { |slug| source_ids[slug] }
        Segment.new(segment: segment.to_s.delete("*"), approach: method.to_s, slugs: slugs,
                    unknown: slugs - known,
                    passages: ids.sum { |id| passages[id].to_i }, entries: ids.sum { |id| entries[id].to_i })
      end

      def source_ids
        @source_ids ||= @catalog[:sources].to_h { |row| [row[:slug], row[:id]] }
      end

      def passages
        @passages ||= @catalog[:source_stats].to_h { |row| [row[:source_id], row[:live_passages]] }
      end

      def entries
        @entries ||= @catalog[:dictionary_stats].group_and_count(:source_id)
                                                .select_append { sum(:entries).as(:entries) }
                                                .to_h { |row| [row[:source_id], row[:entries]] }
      end
    end
  end
end
