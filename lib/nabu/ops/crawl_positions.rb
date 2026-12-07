# frozen_string_literal: true

require "fileutils"
require "json"
require "socket"
require "time"

require_relative "../errors"

module Nabu
  module Ops
    # CRAWL POSITIONS across boxes (architecture §21): one user may run the
    # library on two boxes, each a restore point for the other, and EITHER
    # may continue a paced crawl from the latest point reached. The crawl's
    # position is its canonical tree — the held payloads and the engine's
    # ledger (PacedCrawl) — so it travels with every copy of that tree; what
    # this class adds is the guard against going BACKWARDS.
    #
    # A Position is read OFFLINE from the lanes' diagnoses (no request):
    # held (payloads on disk) and settled (held + every ledgered refusal —
    # the ids the crawl will never ask again; it only grows while a crawl
    # runs), stamped with the newest slice time the ledgers record and the
    # box that read it. A copy is older than another when it has settled
    # fewer ids.
    #
    # The gateway keeps, per source, the newest position THIS box has seen
    # — local/trickle/<slug>.seen.json, the one file it writes (tmp +
    # rename), never carried by a copy (BackupSet::RUNNER_STATE_EXCLUDES):
    # it is this box's own memory. A crawl start records the position it
    # starts from and refuses one older than the mark (#admit!); a crawl's
    # end records where it stopped (#record!). So a box that crawled to
    # 1,005 refuses to resume a copy restored from a box that stopped at
    # 869 — restore the newer copy, or move the mark deliberately with
    # #forget!.
    #
    # What the tooling cannot see is the other box: two boxes must not
    # crawl the same source at the same moment (one user, one crawl per
    # source — stop it on one box before starting it on the other).
    class CrawlPositions
      class Refused < Nabu::Error; end

      SUFFIX = ".seen.json"

      Position = Data.define(:slug, :held, :settled, :at, :box) do
        def older_than?(other) = settled < other.settled

        def to_h = { "slug" => slug, "held" => held, "settled" => settled, "at" => at, "box" => box }

        def self.from_h(hash)
          new(slug: hash.fetch("slug"), held: Integer(hash.fetch("held")), settled: Integer(hash.fetch("settled")),
              at: hash["at"], box: hash["box"])
        end

        def render = "held #{held}, settled #{settled}#{" (last slice #{at})" if at}#{" on #{box}" if box}"
      end

      # The position of a crawl source's lanes (name → PacedCrawl::Engine),
      # read offline; nil when there are no lanes or a diagnosis fails.
      def self.read(slug, engines, box: Socket.gethostname)
        return nil if engines.nil? || engines.empty?

        diagnoses = engines.values.map(&:diagnose)
        held = diagnoses.sum(&:held_count)
        settled = held + diagnoses.sum { |diagnosis| diagnosis.ledgered_counts.values.sum }
        at = diagnoses.filter_map { |diagnosis| diagnosis.last_slice&.fetch("at", nil) }.max
        Position.new(slug: slug, held: held, settled: settled, at: at, box: box)
      rescue Nabu::Error
        nil
      end

      def initialize(dir:)
        @dir = dir
      end

      attr_reader :dir

      def path(slug) = File.join(@dir, "#{slug}#{SUFFIX}")

      # The newest position this box has seen for +slug+, nil when none.
      def seen(slug)
        file = path(slug)
        File.file?(file) ? Position.from_h(JSON.parse(File.read(file))) : nil
      rescue JSON::ParserError, KeyError, ArgumentError, TypeError
        nil
      end

      # Refuse a start from a position older than the newest seen here;
      # otherwise record it as seen. nil position (no lanes) passes.
      def admit!(position)
        return if position.nil?

        mark = seen(position.slug)
        if mark && position.older_than?(mark)
          raise Refused, "#{position.slug}: the crawl position here (#{position.render}) is OLDER than one this " \
                         "box has already seen (#{mark.render}) — a copy from an earlier point was restored " \
                         "over a newer one; restore the newer copy (bin/nabu reconstruct positions shows both), " \
                         "or accept going back with bin/nabu reconstruct positions --forget #{position.slug}"
        end
        record!(position)
      end

      # Raise the mark to +position+ (never lowers it); returns the mark.
      def record!(position)
        return seen(position.slug) if position.nil?

        mark = seen(position.slug)
        return mark if mark && mark.settled > position.settled

        FileUtils.mkdir_p(@dir)
        file = path(position.slug)
        tmp = "#{file}.#{Process.pid}.tmp"
        File.write(tmp, "#{JSON.pretty_generate(position.to_h)}\n")
        File.rename(tmp, file)
        position
      end

      # Drop the mark (the owner's deliberate step back to an older copy).
      def forget!(slug) = FileUtils.rm_f(path(slug))
    end
  end
end
