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
    # then "finished" or "stopped" at its end. Four recorded states belong
    # to the control surface (Ops::LongRuns): "queued" (a follow-up written
    # for the owner to start — no process, no pid), "stopping" (a stop was
    # asked of a live run that has not exited yet), "cancelled" (a queued
    # card stopped before it started) and "died" (a died run the owner
    # closed). What a run CANNOT record is read off at read time, never by
    # a daemon: a "running" or "stopping" card whose pid is gone reads
    # "died" (the run ended without its finish write — killed, crashed,
    # power lost); a "running" card whose pid lives but whose declared
    # heartbeat (heartbeat_every seconds) has been silent for STALL_FACTOR
    # intervals reads "stalled"; one whose elapsed time passes
    # OVERRUN_FACTOR x its announced price reads "overrun" (stalled wins
    # when both hold — silence is the stronger signal). A card that
    # declares no heartbeat never reads stalled; an unpriced one never
    # reads overrun. A recycled pid can only make a dead run read as
    # running — the conservative error (Nabu::ProcessProbe).
    #
    # Writes are whole-file rewrites through tmp + rename, so a reader never
    # sees half a card. Every filesystem or encoding failure surfaces as
    # RunCards::Error — the one error a run's card hooks rescue (Recorder),
    # so writing a card can never fail the run it describes.
    class RunCards
      class Error < Nabu::Error; end

      DIRNAME = "runs"
      # The lock file waiting runs take their turn under (#turn).
      TURN_LOCK = ".turn.lock"
      # const: the card format's version (bumped only by a reader-visible change)
      FORMAT = 1
      # The run kinds a card may name — the overlap table's rows
      # (RunAdmission::CLASSES covers every one; the suite checks it).
      KINDS = %w[crawl sync load index maintain embed lemma reuse rebuild].freeze
      RECORDED_STATES = %w[queued running stopping finished stopped cancelled died].freeze
      # The states a run's own finish write may record.
      TERMINAL_STATES = %w[finished stopped].freeze
      # Every recorded state a card never leaves.
      ENDED_STATES = %w[finished stopped cancelled died].freeze
      LIVE_STATES = %w[running stalled overrun stopping].freeze
      STARTERS = %w[owner loop].freeze
      # const: silent heartbeat intervals after which a live run reads stalled
      STALL_FACTOR = 5
      # const: announced-price multiples after which a live run reads overrun
      OVERRUN_FACTOR = 2
      # The environment variable a starter at a terminal may set to declare
      # itself the loop ("loop"). It only LOWERS: no value of it makes a
      # command without a terminal the owner's.
      STARTER_ENV = "NABU_RUN_BY"
      # The default probe of "is this command typed at a terminal?" — its
      # standard input is one. The suite injects its own (terminal_probe=).
      TERMINAL = -> { $stdin.tty? }

      # One card as read: +state+ is the READ state (queued / running /
      # stalled / overrun / stopping / died / finished / stopped /
      # cancelled), +recorded_state+ what the file says. +queued_at+ and
      # +queued_by+ (what wrote the follow-up) are set on cards that began
      # queued, nil otherwise.
      Card = Data.define(:id, :kind, :scope, :pid, :state, :recorded_state, :started_at, :heartbeat_at,
                         :finished_at, :log, :price_seconds, :price_note, :started_by, :exit_status, :result,
                         :heartbeat_every, :queued_at, :queued_by, :path, :approval, :note) do
        # The queue fields default to nil: a card that never queued; so do
        # +approval+ (the run approval it started under, Ops::RunApprovals)
        # and +note+ (why a queued card waits).
        def initialize(queued_at: nil, queued_by: nil, approval: nil, note: nil, **fields) = super

        def live? = LIVE_STATES.include?(state)
        def queued? = state == "queued"

        # When the card entered the list: its start, else its queueing.
        def listed_at = started_at || queued_at

        def to_h
          { "id" => id, "kind" => kind, "scope" => scope, "pid" => pid, "state" => state,
            "recorded_state" => recorded_state, "live" => live?, "queued" => queued?,
            "queued_at" => RunCards.iso(queued_at), "queued_by" => queued_by,
            "started_at" => RunCards.iso(started_at),
            "heartbeat_at" => RunCards.iso(heartbeat_at), "finished_at" => RunCards.iso(finished_at),
            "log" => log, "price_seconds" => price_seconds, "price_note" => price_note,
            "started_by" => started_by, "exit_status" => exit_status, "result" => result,
            "heartbeat_every" => heartbeat_every, "approval" => approval, "note" => note, "path" => path }
        end

        # When the card last moved: its latest recorded event.
        def changed_at = [queued_at, started_at, finished_at].compact.max
      end

      # The read marker `nabu runs changed --mark` keeps: when, and every
      # card's read state then.
      Mark = Data.define(:at, :states)
      MARK_FILE = "read.mark"

      def self.dir(local_dir) = File.join(local_dir, DIRNAME)

      class << self
        # The "typed at a terminal?" probe (a callable → true/false);
        # the suite sets its own so no test reads the real standard input.
        attr_writer :terminal_probe

        def terminal_probe = @terminal_probe || TERMINAL
      end

      # Is this command typed at a terminal (its standard input is one)?
      def self.at_terminal?(terminal: terminal_probe) = terminal.call ? true : false

      # Who is starting this run (architecture §20, "Who is calling"): the
      # owner only when the command is typed at a terminal; everything
      # else — a scheduled job, a detached child, a chat window's `!`
      # command, an agent's shell — is the loop. NABU_RUN_BY=loop declares
      # the loop from a terminal too; it can lower rights, never raise them.
      # (A detached child never asks: it inherits its card's starter.)
      def self.started_by(env: ENV, terminal: terminal_probe)
        return "loop" if env.fetch(STARTER_ENV, "").to_s.strip == "loop"

        at_terminal?(terminal: terminal) ? "owner" : "loop"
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
                 heartbeat_every: nil, approval: nil)
        raise ArgumentError, "unknown run kind #{kind.inspect} (#{KINDS.join(', ')})" unless KINDS.include?(kind)
        raise ArgumentError, "unknown starter #{started_by.inspect} (#{STARTERS.join(', ')})" unless
          STARTERS.include?(started_by)

        at = now
        id = fresh_id("#{at.strftime('%Y%m%dT%H%M%SZ')}-#{kind}-#{token(scope)}-#{pid}")
        write(id, { "id" => id, "kind" => kind, "scope" => scope.to_s, "pid" => pid, "state" => "running",
                    "started_at" => at.iso8601, "heartbeat_at" => at.iso8601, "finished_at" => nil,
                    "log" => log, "price_seconds" => price_seconds&.to_f, "price_note" => price_note,
                    "started_by" => started_by, "exit_status" => nil, "result" => nil,
                    "heartbeat_every" => heartbeat_every }.merge(approval ? { "approval" => approval } : {}))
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
                      "result" => one_line(result))
        end
      end

      # A QUEUED card: a run written down for the owner to start — no
      # process, no pid, no start time. +queued_by+ says what wrote it
      # (the crawl run whose added documents it would load). One queued
      # card per kind and scope: a second queueing returns the standing
      # card's id and writes nothing.
      def queue!(kind:, scope:, queued_by:)
        raise ArgumentError, "unknown run kind #{kind.inspect} (#{KINDS.join(', ')})" unless KINDS.include?(kind)

        standing = all.find { |card| card.queued? && card.kind == kind && card.scope == scope.to_s }
        return standing.id if standing

        at = now
        id = fresh_id("#{at.strftime('%Y%m%dT%H%M%SZ')}-#{kind}-#{token(scope)}-queued")
        write(id, { "id" => id, "kind" => kind, "scope" => scope.to_s, "pid" => nil, "state" => "queued",
                    "queued_at" => at.iso8601, "queued_by" => one_line(queued_by), "started_at" => nil,
                    "heartbeat_at" => nil, "finished_at" => nil, "log" => nil, "price_seconds" => nil,
                    "price_note" => nil, "started_by" => nil, "exit_status" => nil, "result" => nil,
                    "heartbeat_every" => nil })
        id
      end

      # The starter's fields on a queued card about to start (who, its
      # log, the price announced now); the card stays queued until the
      # run's own process begins it.
      def prime!(id, started_by:, log:, price_seconds:, price_note:, heartbeat_every: nil, approval: nil)
        raise ArgumentError, "unknown starter #{started_by.inspect} (#{STARTERS.join(', ')})" unless
          STARTERS.include?(started_by)

        update(id) do |data|
          expect!(id, data, "queued")
          data.merge!("started_by" => started_by, "log" => log, "price_seconds" => price_seconds&.to_f,
                      "price_note" => price_note, "heartbeat_every" => heartbeat_every)
          data["approval"] = approval if approval
        end
      end

      # Why a card waits (one line): a queued card — a crawl's own load the
      # overlap table held back, say — or a live run — a crawl waiting out
      # a lost network (Ops::Trickle). nil clears it. An ended card takes
      # none: its result says how it ended.
      def note!(id, note:)
        update(id) do |data|
          expect!(id, data, "queued", "running", "stopping")
          data["note"] = one_line(note)
        end
      end

      # The read marker: +states+ ({ id => read state }) as of now.
      def write_mark!(states:)
        FileUtils.mkdir_p(@dir)
        path = File.join(@dir, MARK_FILE)
        tmp = "#{path}.#{Process.pid}.tmp"
        File.write(tmp, "#{JSON.pretty_generate({ 'at' => now.iso8601, 'states' => states })}\n")
        File.rename(tmp, path)
      rescue SystemCallError, IOError, JSON::GeneratorError => e
        FileUtils.rm_f(tmp) if tmp
        raise Error, "run-card read marker: #{e.class}: #{e.message}"
      end

      # The marker last written, nil when none (or unreadable).
      def read_mark
        path = File.join(@dir, MARK_FILE)
        return nil unless File.file?(path)

        data = JSON.parse(File.read(path))
        Mark.new(at: time(data.fetch("at")), states: data.fetch("states").to_h)
      rescue SystemCallError, IOError, JSON::ParserError, KeyError, ArgumentError, TypeError
        nil
      end

      # The turn: +block+ run under an exclusive lock on TURN_LOCK beside
      # the cards, so that runs waiting behind the same writer look at the
      # live runs and take their card one at a time (LongRuns.await_turn).
      # Returns the block's value.
      def turn(&block)
        FileUtils.mkdir_p(@dir)
        File.open(File.join(@dir, TURN_LOCK), File::RDWR | File::CREAT, 0o644) do |file|
          file.flock(File::LOCK_EX)
          block.call
        end
      end

      # The run's own process takes its queued card: running, its pid, its
      # start time. Only a queued card begins.
      def begin!(id, pid:)
        update(id) do |data|
          expect!(id, data, "queued")
          at = now.iso8601
          data.merge!("state" => "running", "pid" => pid, "started_at" => at, "heartbeat_at" => at)
        end
      end

      # A stop was asked of a live run: "stopping" until its own finish
      # write (or its death) ends it. Idempotent.
      def stopping!(id)
        update(id) do |data|
          expect!(id, data, "running", "stopping")
          data["state"] = "stopping"
          data["stop_requested_at"] ||= now.iso8601
        end
      end

      # A queued card stopped before it started.
      def cancel!(id, result:)
        update(id) do |data|
          expect!(id, data, "queued")
          data.merge!("state" => "cancelled", "finished_at" => now.iso8601, "result" => one_line(result))
        end
      end

      # A run that READS died (its pid gone without its finish write),
      # closed by the owner: recorded "died" with the close time and one
      # line, so it no longer counts as a run that should be live.
      def close_dead!(id, result:)
        card = find(id)
        raise Error, "run card #{id}: no such card" if card.nil?
        raise Error, "run card #{id} reads #{card.state}, not died" unless
          card.state == "died" && !ENDED_STATES.include?(card.recorded_state)

        update(card.id) do |data|
          data.merge!("state" => "died", "finished_at" => now.iso8601, "result" => one_line(result))
        end
      end

      # A run that READS died whose own log shows it completed (the run
      # died after its last step, before its finish write): recorded
      # "finished", exit 0, at +finished_at+ (the log's last DONE), with
      # one line saying it was reconciled. The control surface reads the
      # log (LongRuns::Control#reconcile!); only a died card closes so.
      def reconcile!(id, finished_at:, result:)
        card = find(id)
        raise Error, "run card #{id}: no such card" if card.nil?
        raise Error, "run card #{id} reads #{card.state}, not died" unless
          card.state == "died" && !ENDED_STATES.include?(card.recorded_state)

        update(card.id) do |data|
          data.merge!("state" => "finished", "finished_at" => finished_at.utc.iso8601, "exit_status" => 0,
                      "result" => one_line(result), "reconciled_at" => now.iso8601)
        end
      end

      # A card carried to ANOTHER box while its run was live (a copy of
      # local/ taken mid-run — Reconstruction::Carry rewrites the COPY's
      # cards through this verb): on the destination no process of it
      # exists, so it arrives "stopped", pid stripped, ended at its last
      # sign of life (heartbeat, else start — never the copy's clock, so a
      # repeated copy writes the same bytes), its result line saying how
      # to resume it there. Only a card recorded running or stopping is
      # carried; any other is left as it is. Returns true when it wrote.
      def carry!(id, result:)
        data = JSON.parse(File.read(path_for(id)))
        return false unless %w[running stopping].include?(data["state"])

        data.merge!("state" => "stopped", "pid" => nil, "exit_status" => nil, "result" => one_line(result),
                    "finished_at" => data["heartbeat_at"] || data["started_at"], "carried" => true)
        write(id, data.except("format"))
        true
      rescue SystemCallError, IOError, JSON::ParserError => e
        raise Error, "run card #{id}: #{e.class}: #{e.message}"
      end

      # -- the reader -------------------------------------------------------------

      # Every card, live first, then queued, then the ended ones, each
      # group newest first. Absent dir → [].
      def all
        @unreadable = []
        cards = Dir.glob(File.join(@dir, "*.json")).filter_map { |path| load(path) }
        live, rest = cards.partition(&:live?)
        queued, ended = rest.partition(&:queued?)
        [live, queued, ended].flat_map { |group| group.sort_by { |card| [-card.listed_at.to_f, card.id] } }
      end

      # The log path of a run the control surface starts (beside its card).
      def log_path(id) = File.join(@dir, "#{id}.log")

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

      def one_line(text) = text.to_s.lines.first&.chomp

      def expect!(id, data, *states)
        return if states.include?(data["state"])

        raise Error, "run card #{id} is #{data['state']}, not #{states.join(' or ')}"
      end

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
        data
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
                 result: data["result"], heartbeat_every: data["heartbeat_every"],
                 queued_at: time(data["queued_at"]), queued_by: data["queued_by"], path: path,
                 approval: data["approval"], note: data["note"])
      rescue SystemCallError, IOError, JSON::ParserError, KeyError, ArgumentError, TypeError
        @unreadable << path
        nil
      end

      def read_state(data, recorded)
        return recorded unless %w[running stopping].include?(recorded)
        return "died" unless @alive.call(data["pid"])
        return recorded if recorded == "stopping"
        return "stalled" if stalled?(data)
        return "overrun" if overrun?(data)

        "running"
      end

      def stalled?(data)
        every = data["heartbeat_every"]
        beat = time(data["heartbeat_at"])
        return false if every.nil? || beat.nil?

        now - beat > every.to_f * STALL_FACTOR
      end

      def overrun?(data)
        price = data["price_seconds"]
        started = time(data["started_at"])
        return false if price.nil? || started.nil?

        now - started > price.to_f * OVERRUN_FACTOR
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

        # What the run is waiting on, on its card (nil clears it); nothing
        # before the card exists.
        def note!(text)
          return if @id.nil?

          guard { @cards.note!(@id, note: text) }
        end

        # Take a queued card (written and primed by the control surface)
        # as this process's run: the card begins, and the recorder beats
        # and finishes it from here on. A failed begin leaves the recorder
        # silent, as a failed start does.
        def adopt!(id, pid:, heartbeat_every: nil)
          @every = heartbeat_every || BEAT_FLOOR
          @id = guard { @cards.begin!(id, pid: pid) } && id
          @last_beat = @cards.now
          @id
        end

        # Write a QUEUED follow-up card (a load after a crawl that added
        # documents); its id, or nil when the write failed.
        def queue!(kind:, scope:, queued_by:)
          guard { @cards.queue!(kind: kind, scope: scope, queued_by: queued_by) }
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
