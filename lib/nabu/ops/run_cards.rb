# frozen_string_literal: true

require "fileutils"
require "json"
require "time"

require_relative "../errors"
require_relative "../process_probe"

module Nabu
  module Ops
    # The RUN CARDS (architecture §20): one small JSON file per long run
    # under local/runs/ — what the run is (kind, scope), its process (pid),
    # its clock (started / heartbeat / finished, UTC), its recorded state,
    # its log, the price it announced at start (nil = unpriced, said
    # plainly), who started it (owner / loop) and how it ended (exit status
    # + one result line). This class is the ONE gateway that writes them
    # (the derivability law's writer census); `nabu runs` and the overlap
    # table (Ops::RunAdmission) read them back.
    #
    # Operational state, not library state: a card is never read by a
    # rebuild and nothing derives from it; losing local/runs/ loses only the
    # history of what ran. (Under ops/, outside the derivation fingerprint's
    # shared core: nothing here shapes a derived row.)
    #
    # A run records only what it can know about itself: "running" at start,
    # then "finished" or "stopped" at its end. What it CANNOT record is read
    # off at read time, never by a daemon: a "running" card whose pid is
    # gone reads "died" (the run ended without its finish write — killed,
    # crashed, power lost); a "running" card whose pid lives but whose
    # declared heartbeat (heartbeat_every seconds) has been silent for
    # STALL_FACTOR intervals reads "stalled". A card that declares no
    # heartbeat never reads stalled. A recycled pid can only make a dead run
    # read as running — the conservative error (Nabu::ProcessProbe).
    #
    # Writes are whole-file rewrites through tmp + rename, so a reader never
    # sees half a card. Every filesystem or encoding failure surfaces as
    # RunCards::Error — the one error a run's card hooks rescue (Recorder),
    # so writing a card can never fail the run it describes.
    class RunCards
      class Error < Nabu::Error; end

      DIRNAME = "runs"
      # const: the card format's version (bumped only by a reader-visible change)
      FORMAT = 1
      # The run kinds a card may name — the overlap table's rows
      # (RunAdmission::CLASSES covers every one; the suite checks it).
      KINDS = %w[crawl sync load index maintain embed lemma reuse rebuild].freeze
      RECORDED_STATES = %w[running finished stopped].freeze
      TERMINAL_STATES = %w[finished stopped].freeze
      LIVE_STATES = %w[running stalled].freeze
      STARTERS = %w[owner loop].freeze
      # const: silent heartbeat intervals after which a live run reads stalled
      STALL_FACTOR = 5
      # The environment variable a starter sets to declare itself ("loop");
      # anything else, or nothing, is the owner.
      STARTER_ENV = "NABU_RUN_BY"

      # One card as read: +state+ is the READ state (running / stalled /
      # died / finished / stopped), +recorded_state+ what the file says.
      Card = Data.define(:id, :kind, :scope, :pid, :state, :recorded_state, :started_at, :heartbeat_at,
                         :finished_at, :log, :price_seconds, :price_note, :started_by, :exit_status, :result,
                         :heartbeat_every, :path) do
        def live? = LIVE_STATES.include?(state)

        def to_h
          { "id" => id, "kind" => kind, "scope" => scope, "pid" => pid, "state" => state,
            "recorded_state" => recorded_state, "live" => live?, "started_at" => RunCards.iso(started_at),
            "heartbeat_at" => RunCards.iso(heartbeat_at), "finished_at" => RunCards.iso(finished_at),
            "log" => log, "price_seconds" => price_seconds, "price_note" => price_note,
            "started_by" => started_by, "exit_status" => exit_status, "result" => result,
            "heartbeat_every" => heartbeat_every, "path" => path }
        end
      end

      def self.dir(local_dir) = File.join(local_dir, DIRNAME)

      # Who is starting this run: the declared starter ($NABU_RUN_BY=loop),
      # else the owner — the owner-fired kinds (rebuild, trickle) are the
      # owner's by rule unless a starter says otherwise.
      def self.started_by(env: ENV)
        value = env.fetch(STARTER_ENV, "").to_s.strip
        STARTERS.include?(value) ? value : "owner"
      end

      def self.iso(time) = time&.utc&.iso8601

      def initialize(dir:, now: -> { Time.now.utc }, alive: ProcessProbe.method(:alive?))
        @dir = dir
        @now = now
        @alive = alive
        @unreadable = []
      end

      attr_reader :dir

      # Card files the last #all could not parse (skipped, never fatal).
      attr_reader :unreadable

      # The gateway's clock (UTC) — the Recorder's beat throttle reads it.
      def now = @now.call.utc

      # -- the writer -------------------------------------------------------------

      # Write a new "running" card; returns its id.
      def start!(kind:, scope:, pid:, started_by:, log: nil, price_seconds: nil, price_note: nil,
                 heartbeat_every: nil)
        raise ArgumentError, "unknown run kind #{kind.inspect} (#{KINDS.join(', ')})" unless KINDS.include?(kind)
        raise ArgumentError, "unknown starter #{started_by.inspect} (#{STARTERS.join(', ')})" unless
          STARTERS.include?(started_by)

        at = now
        id = fresh_id("#{at.strftime('%Y%m%dT%H%M%SZ')}-#{kind}-#{token(scope)}-#{pid}")
        write(id, { "id" => id, "kind" => kind, "scope" => scope.to_s, "pid" => pid, "state" => "running",
                    "started_at" => at.iso8601, "heartbeat_at" => at.iso8601, "finished_at" => nil,
                    "log" => log, "price_seconds" => price_seconds&.to_f, "price_note" => price_note,
                    "started_by" => started_by, "exit_status" => nil, "result" => nil,
                    "heartbeat_every" => heartbeat_every })
        id
      end

      # Stamp the heartbeat.
      def beat!(id)
        update(id) { |data| data["heartbeat_at"] = now.iso8601 }
      end

      # The run's end: "finished" (exit_status says how) or "stopped" (a
      # requested stop / interrupt), with its one result line.
      def finish!(id, state:, exit_status:, result:)
        raise ArgumentError, "a run finishes #{TERMINAL_STATES.join(' or ')}, not #{state.inspect}" unless
          TERMINAL_STATES.include?(state)

        update(id) do |data|
          at = now.iso8601
          data.merge!("state" => state, "finished_at" => at, "heartbeat_at" => at, "exit_status" => exit_status,
                      "result" => result.to_s.lines.first&.chomp)
        end
      end

      # -- the reader -------------------------------------------------------------

      # Every card, live first, each group newest first. Absent dir → [].
      def all
        @unreadable = []
        cards = Dir.glob(File.join(@dir, "*.json")).filter_map { |path| load(path) }
        live, rest = cards.partition(&:live?)
        [live, rest].flat_map { |group| group.sort_by { |card| [-card.started_at.to_f, card.id] } }
      end

      def live = all.select(&:live?)

      # The card whose id is +ref+ or starts with it; nil when none; Error
      # when several match.
      def find(ref)
        cards = all
        exact = cards.find { |card| card.id == ref }
        return exact if exact

        matches = cards.select { |card| card.id.start_with?(ref.to_s) }
        raise Error, "#{matches.size} run cards match #{ref.inspect}: #{matches.map(&:id).join(', ')}" if
          matches.size > 1

        matches.first
      end

      private

      def token(scope)
        text = scope.to_s.downcase.gsub(/[^a-z0-9]+/, "-").gsub(/\A-+|-+\z/, "")
        text.empty? ? "none" : text
      end

      def path_for(id) = File.join(@dir, "#{id}.json")

      # +base+, or base-2, base-3… when one process starts two runs of the
      # same kind and scope inside one second (a card is never overwritten).
      def fresh_id(base)
        id = base
        serial = 1
        id = "#{base}-#{serial += 1}" while File.exist?(path_for(id))
        id
      end

      def write(id, data)
        FileUtils.mkdir_p(@dir)
        path = path_for(id)
        tmp = "#{path}.#{Process.pid}.tmp"
        File.write(tmp, "#{JSON.pretty_generate(data.merge('format' => FORMAT))}\n")
        File.rename(tmp, path)
      rescue SystemCallError, IOError, JSON::GeneratorError => e
        FileUtils.rm_f(tmp) if tmp
        raise Error, "run card #{id}: #{e.class}: #{e.message}"
      end

      def update(id)
        data = JSON.parse(File.read(path_for(id)))
        yield data
        write(id, data.except("format"))
      rescue SystemCallError, IOError, JSON::ParserError => e
        raise Error, "run card #{id}: #{e.class}: #{e.message}"
      end

      def load(path)
        data = JSON.parse(File.read(path))
        recorded = data.fetch("state")
        Card.new(id: data.fetch("id"), kind: data["kind"], scope: data["scope"], pid: data["pid"],
                 state: read_state(data, recorded), recorded_state: recorded,
                 started_at: time(data["started_at"]), heartbeat_at: time(data["heartbeat_at"]),
                 finished_at: time(data["finished_at"]), log: data["log"], price_seconds: data["price_seconds"],
                 price_note: data["price_note"], started_by: data["started_by"], exit_status: data["exit_status"],
                 result: data["result"], heartbeat_every: data["heartbeat_every"], path: path)
      rescue SystemCallError, IOError, JSON::ParserError, KeyError, ArgumentError, TypeError
        @unreadable << path
        nil
      end

      def read_state(data, recorded)
        return recorded unless recorded == "running"
        return "died" unless @alive.call(data["pid"])

        every = data["heartbeat_every"]
        beat = time(data["heartbeat_at"])
        return "running" if every.nil? || beat.nil?

        now - beat > every.to_f * STALL_FACTOR ? "stalled" : "running"
      end

      def time(text) = text && Time.iso8601(text.to_s).utc

      # A card hook that can never fail the run it describes: every gateway
      # error is rescued and reported as ONE line through +warn+ (the run's
      # own log), after which the recorder falls silent. Beats are throttled
      # to one write per the card's heartbeat_every, or per BEAT_FLOOR when
      # the card declares none (it then never reads stalled, but its
      # heartbeat still says when the run last showed signs of life) — so a
      # caller may beat from a hot progress callback.
      class Recorder
        # const: the beat-write throttle (seconds) for a card declaring no heartbeat
        BEAT_FLOOR = 60

        def initialize(cards:, warn:)
          @cards = cards
          @warn = warn
          @id = nil
          @failed = false
        end

        attr_reader :id

        def start!(**fields)
          @every = fields[:heartbeat_every] || BEAT_FLOOR
          @id = guard { @cards.start!(**fields) }
          @last_beat = @cards.now
          @id
        end

        def beat!
          return if @id.nil?

          now = @cards.now
          return if now - @last_beat < @every

          @last_beat = now
          guard { @cards.beat!(@id) }
        end

        def finish!(state:, exit_status:, result:)
          return if @id.nil?

          guard { @cards.finish!(@id, state: state, exit_status: exit_status, result: result) }
        end

        private

        def guard
          yield
        rescue RunCards::Error => e
          unless @failed
            @warn.call("run card: could not write (#{e.message}) — the run continues; `nabu runs` will not show it")
          end
          @failed = true
          nil
        end
      end
    end
  end
end
