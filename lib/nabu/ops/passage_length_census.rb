# frozen_string_literal: true

require_relative "../store/passage_lengths"

module Nabu
  module Ops
    # `rake "passages:lengths[threshold]"` — the census of passages of
    # extreme length over the live catalogue (Store::PassageLengths),
    # read-only: how many live passages reach the threshold in each source,
    # then the longest by urn. What it finds is the work list for the
    # adapters that file a whole book as one passage.
    class PassageLengthCensus
      def initialize(catalog:, threshold: Store::PassageLengths::THRESHOLD, top: Store::PassageLengths::TOP)
        @catalog = catalog
        @threshold = threshold
        @top = top
      end

      def census = @census ||= Store::PassageLengths.census(@catalog, threshold: @threshold, top: @top)

      def report
        counted = census
        bound = "#{figure(counted.threshold)} characters or more"
        return "passages:lengths — no live passage of #{bound}" if counted.total.zero?

        lines = ["passages:lengths — #{figure(counted.total)} live passages of #{bound}, " \
                 "in #{counted.per_source.size} #{counted.per_source.size == 1 ? 'source' : 'sources'}"]
        lines << "  per source (passages · longest):"
        width = counted.per_source.map { |count| count.source.length }.max
        many = counted.per_source.map { |count| figure(count.passages).length }.max
        long = counted.per_source.map { |count| figure(count.longest).length }.max
        counted.per_source.each do |count|
          lines << "    #{count.source.ljust(width)}  #{figure(count.passages).rjust(many)}  " \
                   "#{figure(count.longest).rjust(long)}"
        end
        lines << "  the longest #{counted.longest.size}:"
        size = counted.longest.map { |long| figure(long.characters).length }.max
        counted.longest.each do |long|
          lines << "    #{figure(long.characters).rjust(size)}  #{long.urn}  (#{long.source})"
        end
        lines.join("\n")
      end

      private

      def figure(number) = number.to_s.reverse.scan(/\d{1,3}/).join(",").reverse
    end
  end
end
