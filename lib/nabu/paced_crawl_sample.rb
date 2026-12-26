# frozen_string_literal: true

require_relative "errors"
require_relative "paced_crawl"

module Nabu
  module PacedCrawl
    # THE WIDER SAMPLE before a long read is asked (architecture §19): a
    # source's fixtures are a few items, and a long read built on them
    # alone has stopped on what they did not carry (character names no
    # fixture used, one item the server could not build). Before the read
    # is put to the owner, every EVERY-th listed item not yet held — at
    # most CAP, the stride widened so they spread over the whole list — is
    # asked through each lane's REAL fetch_one at the lane's own delay
    # (Engine#ask_one: nothing ledgered), and every body it stored is
    # parsed by the adapter. Every stop is reported: an item not served,
    # a lane verdict (refused, empty), a body the parser cannot read. A
    # refusal or anything else that would stop a read ends the sample and
    # is its last stop. A served body stays held, so the read does not ask
    # for it again.
    class Sample
      # const: every twentieth listed item — the measure the first CELT
      # read's quarantine set for a sample wider than the fixtures
      EVERY = 20
      # const: at most this many items asked in one sample (politeness: a
      # sample costs at most CAP requests, and their retries, at the lane's
      # delay)
      CAP = 40
      # const: stops quoted in the one-line report (the rest are counted)
      SHOWN = 8

      Stop = Data.define(:order, :id, :what)

      # +unlisted+: the lanes whose list is empty (not held, and no
      # crawl-list hook seeded it) — a sample over them read nothing, and
      # says so rather than "nothing stopped".
      Result = Data.define(:every, :listed, :asked, :served, :parsed, :stops, :ended, :unlisted) do
        def initialize(unlisted: 0, **rest) = super

        # Nothing was listed because the list is not held: the sample read
        # nothing, so it is no clean sample (the standalone call refuses it).
        def read_nothing? = unlisted.positive? && listed.zero? && stops.empty?

        def line
          return not_listed if read_nothing?

          head = "every #{ordinal(every)} of #{listed} listed not yet held: #{asked} asked, #{served} served, " \
                 "#{parsed} parsed"
          head = "#{head}; #{unlisted} lane(s) list nothing (their list is not held)" if unlisted.positive?
          return "#{head}; nothing left to sample" if listed.zero? && stops.empty? && ended.nil?
          return "#{head}; nothing stopped" if stops.empty? && ended.nil?

          shown = stops.sort_by(&:order).first(SHOWN).map { |stop| "#{stop.id} #{stop.what}" }
          shown << "… #{stops.size - SHOWN} more" if stops.size > SHOWN
          text = "#{head}; #{stops.size} stop(s): #{shown.join('; ')}"
          ended ? "#{text}; sample ended: #{ended}" : text
        end

        private

        def not_listed
          text = "the list is not held (#{unlisted} lane(s) list nothing): nothing asked, nothing sampled"
          ended ? "#{text}; sample ended: #{ended}" : text
        end

        def ordinal(number)
          suffix = (11..13).cover?(number % 100) ? "th" : { 1 => "st", 2 => "nd", 3 => "rd" }.fetch(number % 10, "th")
          "#{number}#{suffix}"
        end
      end

      # Every EVERY-th of +ids+ (the EVERY-th, the 2×EVERY-th, …), the
      # stride widened so at most +cap+ are taken; a list shorter than the
      # stride gives its middle item.
      def self.pick(ids, every: EVERY, cap: CAP)
        return [] if ids.empty?

        stride = [every, (ids.size.to_f / cap).ceil].max
        return [ids[ids.size / 2]] if ids.size < stride

        (stride - 1).step(ids.size - 1, stride).map { |index| ids[index] }.first(cap)
      end

      def initialize(adapter:, workdir:, every: EVERY, cap: CAP, progress: nil)
        @adapter = adapter
        @workdir = workdir
        @every = every
        @cap = cap
        @progress = progress
      end

      def run!
        stops = []
        tally = { listed: 0, asked: 0, served: 0, stride: @every, unlisted: 0 }
        before = files
        ended = ask_lanes(tally, stops)
        parsed = parse_fresh(files - before, stops)
        Result.new(every: tally[:stride], listed: tally[:listed], asked: tally[:asked], served: tally[:served],
                   parsed: parsed, stops: stops, ended: ended, unlisted: tally[:unlisted])
      end

      private

      # The lanes' picks asked in turn; the message of what ended the
      # sample early, or nil. A list not yet held is fetched first through
      # the crawl-list hook (PacedCrawl.census_seed), as a crawl start does
      # — its body counts among the bodies read.
      def ask_lanes(tally, stops)
        PacedCrawl.census_seed(@adapter, @workdir, @progress)&.call
        @adapter.paced_crawls(@workdir, progress: @progress).each_value do |engine|
          next tally[:unlisted] += 1 if engine.universe_empty?

          ids = engine.selectable
          picks = self.class.pick(ids, every: @every, cap: @cap)
          tally[:listed] += ids.size
          tally[:stride] = [tally[:stride], (ids.size.to_f / @cap).ceil].max
          picks.each do |id|
            tally[:asked] += 1
            outcome = engine.ask_one(id)
            next tally[:served] += 1 if outcome.ok?

            stops << Stop.new(order: @order = (@order || 0) + 1, id: id, what: verdict(outcome))
          end
        end
        nil
      rescue Nabu::Error => e
        e.message
      end

      def verdict(outcome)
        status = outcome.http_status ? " (HTTP #{outcome.http_status})" : ""
        return "not served#{status}" if outcome.unserved?
        return "stopped the read: #{outcome.reason}" if outcome.halt?

        "#{outcome.status}#{status}"
      end

      # Every document whose file the sample stored, built through the
      # adapter's full parse (its passages, never only its lines); the
      # count that parsed. A source whose document gathers many listed
      # items (a manuscript of pages) is not complete after a sample, so
      # discover would not yield it: its sample_refs(workdir, fresh) hook
      # names the documents the fresh files belong to, complete or not.
      def parse_fresh(fresh, stops)
        return 0 if fresh.empty?

        refs = sample_refs(fresh)
        return 0 if refs.nil?

        fresh = fresh.to_set
        refs.count do |ref|
          next false unless @adapter.respond_to?(:sample_refs) || fresh?(ref, fresh)

          @adapter.parse(ref)
          true
        rescue Nabu::ParseError, Nabu::ValidationError => e
          stops << Stop.new(order: @order = (@order || 0) + 1, id: ref.id,
                            what: e.message.delete_prefix("#{ref.id}: ").delete_prefix("#{ref.id} "))
          false
        end
      end

      def sample_refs(fresh)
        return @adapter.sample_refs(@workdir, fresh) if @adapter.respond_to?(:sample_refs)

        @adapter.discover(@workdir) if @adapter.respond_to?(:discover)
      end

      def fresh?(ref, fresh)
        path = File.expand_path(ref.path.to_s)
        fresh.include?(path) || (File.directory?(path) && fresh.any? { |file| file.start_with?("#{path}/") })
      end

      def files = Dir.glob(File.join(File.expand_path(@workdir), "**", "*")).select { |path| File.file?(path) }
    end
  end
end
