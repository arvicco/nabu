# frozen_string_literal: true

require "fileutils"
require "time"
require "yaml"

require_relative "../errors"
require_relative "../eta"
require_relative "../process_probe"

module Nabu
  module Ops
    # The RUN APPROVALS (architecture §20): the owner's written approvals
    # of long runs the loop may start — and restart if they died — without
    # asking again. One small YAML file per approval under
    # local/config/run_approvals/<id>.yml (an owner ruling: instance state
    # beside grants.yml and the creep acceptances), and this class the ONE
    # gateway that writes them (the derivability writer census).
    #
    # An approval names a run KIND and an exact SCOPE, its LIMITS, the
    # price the run announced when the owner approved it, the owner's
    # words verbatim, the date, and every run started under it with what
    # each consumed. Limits are absolute (hours, passages, bytes — each
    # only where the kind's runner can meter it, SUPPORTED), a SHARE OF A
    # WHOLE (percent of a named, measurable whole — WHOLES; the whole is
    # measured when the first run under the approval starts and frozen
    # there, so a restart never re-bases it), or both, the tighter binding.
    # A share is never an overrun tolerance over a price.
    #
    # The limits are checked HERE, never left to the starter: #begin_run!
    # (under the file lock) settles any run that died, refuses beside a
    # live sibling, a revoked approval or a spent limit, and returns the
    # run's allotment — what is left of every limit after every earlier
    # run's consumption. Restarts therefore never add up to more than was
    # approved. The runner's Guard enforces the allotment while the run
    # runs and writes its consumption back (#progress!, #end_run!).
    #
    # Conservative accounting where a number is unknown: a run still live
    # is charged its whole passages allotment; a run that died is charged
    # its last recorded time plus one progress interval (TICK), the
    # store's growth since its start when that is larger than its last
    # record, and its whole passages allotment unless it recorded a count.
    #
    # Only the owner approves or revokes: a starter declaring
    # NABU_RUN_BY=loop is refused (OWNER_ONLY). Under ops/, outside the
    # derivation fingerprint: nothing here shapes a derived row.
    class RunApprovals
      class Error < Nabu::Error; end
      # A rule says no: the line names the limit or the mismatch.
      class Refused < Nabu::Error; end

      DIRNAME = "run_approvals"
      # const: the approval file format's version
      FORMAT = 1
      # The meters each kind's runner can enforce while it runs.
      SUPPORTED = {
        "crawl" => %w[hours], "load" => %w[hours], "embed" => %w[hours passages bytes],
        "lemma" => %w[hours passages bytes], "reuse" => %w[hours bytes], "maintain" => %w[hours]
      }.freeze
      # The measurable wholes a share may name, per kind, and the meter
      # the share bounds.
      WHOLES = { "embed" => { "unembedded" => "passages" } }.freeze
      # const: seconds between a guarded run's progress writes — also the
      # surcharge a died run pays on its last recorded time
      TICK = 60
      OWNER_ONLY = "approvals are the owner's: the loop (NABU_RUN_BY=loop) may not approve or revoke"
      MONOTONIC = -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }

      # What the owner wrote. nil = that form is not used.
      Limits = Data.define(:hours, :passages, :bytes, :share_percent, :share_of) do
        def initialize(hours: nil, passages: nil, bytes: nil, share_percent: nil, share_of: nil)
          super(hours: hours&.to_f, passages: passages&.to_i, bytes: bytes&.to_i,
                share_percent: share_percent&.to_f, share_of: share_of&.to_s)
        end

        def self.from_h(hash) = new(**(hash || {}).transform_keys(&:to_sym).slice(*members))

        def to_h = members.to_h { |member| [member.to_s, public_send(member)] }

        def none? = hours.nil? && passages.nil? && bytes.nil? && share_percent.nil?

        def share? = !share_percent.nil?

        def render
          parts = []
          parts << "#{Nabu::Eta.format_seconds(hours * 3600)} elapsed" if hours
          parts << "#{Nabu::Eta.commas(passages)} passages" if passages
          parts << "#{Nabu::Eta.commas(bytes)} bytes" if bytes
          parts << "#{format('%g', share_percent)}% of #{share_of}" if share?
          parts.join(", ")
        end
      end

      # What is left (or allotted) on each meter; nil = not limited.
      Budget = Data.define(:seconds, :passages, :bytes) do
        # [meter, left] of the first spent meter, nil when none is.
        def spent
          { "hours" => seconds, "passages" => passages, "bytes" => bytes }.find { |_, left| left && left <= 0 }
        end
      end

      Whole = Data.define(:name, :value, :measured_at, :run)

      # One run started under an approval and what it consumed.
      Entry = Data.define(:id, :pid, :started_at, :allotted, :start_size, :spent_seconds, :spent_bytes, :passages,
                          :ended_at, :ending) do
        def ended? = !ended_at.nil?
      end

      Approval = Data.define(:id, :kind, :scope, :limits, :price_seconds, :price_note, :words, :approved_at,
                             :revoked_at, :whole, :runs, :path) do
        def revoked? = !revoked_at.nil?
        def approved_on = approved_at&.utc&.strftime("%Y-%m-%d")
        def whole_unmeasured? = limits.share? && whole.nil?

        # The passages limit in force: the absolute, the share of the
        # measured whole, or the tighter of the two; nil when neither.
        def passage_limit
          share = (limits.share_percent * whole.value / 100.0).floor if limits.share? && whole
          [limits.passages, share].compact.min
        end
      end

      def self.dir(local_dir) = File.join(local_dir, "config", DIRNAME)

      def initialize(dir:, now: -> { Time.now.utc }, alive: ProcessProbe.method(:alive?))
        @dir = dir
        @now = now
        @alive = alive
      end

      attr_reader :dir

      # -- the owner's verbs ---------------------------------------------------------

      # Write a new approval; returns its id. Refuses the loop, an
      # unknown kind, missing words or limits, and a limit the kind's
      # runner cannot meter.
      def approve!(kind:, scope:, limits:, words:, price_seconds:, price_note:, started_by:)
        raise Refused, OWNER_ONLY unless started_by == "owner"

        validate!(kind, scope, limits, words)
        at = now
        id = fresh_id("#{at.strftime('%Y%m%d')}-#{kind}-#{token(scope)}")
        write(id, { "id" => id, "kind" => kind, "scope" => scope.to_s, "limits" => limits.to_h,
                    "price_seconds" => price_seconds&.to_f, "price_note" => price_note, "words" => words.to_s,
                    "approved_at" => at.iso8601, "revoked_at" => nil, "whole" => nil, "runs" => [] })
        id
      end

      def revoke!(ref, started_by:)
        raise Refused, OWNER_ONLY unless started_by == "owner"

        approval = find!(ref)
        locked(approval.id) do |data|
          raise Refused, "approval #{approval.id} is already revoked (#{data['revoked_at']})" if data["revoked_at"]

          data["revoked_at"] = now.iso8601
        end
        approval.id
      end

      # -- the reader ------------------------------------------------------------------

      # Every approval, newest first.
      def all
        Dir.glob(File.join(@dir, "*.yml")).map { |path| load(path) }.sort_by { |a| [-a.approved_at.to_f, a.id] }
      end

      # The approval whose id is +ref+ or starts with it; nil when none.
      def find(ref)
        approvals = all
        exact = approvals.find { |approval| approval.id == ref }
        return exact if exact

        matches = approvals.select { |approval| approval.id.start_with?(ref.to_s) }
        raise Error, "#{matches.size} approvals match #{ref.inspect}: #{matches.map(&:id).join(', ')}" if
          matches.size > 1

        matches.first
      end

      def find!(ref) = find(ref) || raise(Refused, "no run approval matches #{ref.inspect}")

      # The unrevoked approvals for exactly +kind+ and +scope+, newest first.
      def matching(kind:, scope:)
        all.select { |approval| approval.kind == kind && approval.scope == scope.to_s && !approval.revoked? }
      end

      # What every run under +approval+ has consumed (Budget-shaped, each
      # meter a number). +size_now+: the kind's store size now (a died
      # run's growth), nil when the kind has no bytes meter.
      def consumed(approval, size_now: nil)
        totals = { seconds: 0.0, passages: 0, bytes: 0 }
        approval.runs.each do |entry|
          seconds, passages, bytes = charge(entry, size_now)
          totals[:seconds] += seconds
          totals[:passages] += passages
          totals[:bytes] += bytes
        end
        Budget.new(**totals)
      end

      # What is left of every limit; nil on a meter the approval does not
      # limit.
      def remaining(approval, size_now: nil)
        used = consumed(approval, size_now: size_now)
        limits = approval.limits
        passages = approval.passage_limit
        Budget.new(seconds: limits.hours && ((limits.hours * 3600) - used.seconds),
                   passages: passages && (passages - used.passages),
                   bytes: limits.bytes && (limits.bytes - used.bytes))
      end

      # The one line saying why +approval+ admits no further run, nil
      # when it does (the start's pre-check and #begin_run! share it).
      def refusal(approval, size_now: nil)
        return "approval #{approval.id} was revoked on #{approval.revoked_at.utc.strftime('%Y-%m-%d')}" if
          approval.revoked?
        return "the share's whole (#{approval.limits.share_of}) is not measured yet" if approval.whole_unmeasured?

        meter, = remaining(approval, size_now: size_now).spent
        return nil unless meter

        "approval #{approval.id}: its #{meter} limit is spent (#{spent_line(approval, meter, size_now)})"
      end

      def live_entry(approval) = approval.runs.find { |entry| !entry.ended? && @alive.call(entry.pid) }

      # -- the runner's verbs ------------------------------------------------------------

      # The first start's measurement of the share's whole — written once;
      # a later call (a restart) leaves the frozen value alone.
      def record_whole!(ref, name:, value:, run:)
        locked(find!(ref).id) do |data|
          next if data["whole"]

          data["whole"] = { "name" => name, "value" => value.to_i, "measured_at" => now.iso8601, "run" => run }
        end
      end

      # Begin a run under the approval: settle died runs, refuse beside a
      # live sibling, a revocation or a spent limit, record the run with
      # its allotment (what is left), and return that allotment (Budget).
      # +size+: a callable measuring the kind's store (bytes meter).
      def begin_run!(ref, run_id:, pid:, size: nil)
        size_now = size&.call
        allotted = nil
        locked(find!(ref).id) do |data|
          settle_died!(data, size_now)
          approval = from_data(data, nil)
          live = live_entry(approval)
          raise Refused, "approval #{approval.id} already has a live run (#{live.id}, pid #{live.pid})" if live

          line = refusal(approval, size_now: size_now)
          raise Refused, line if line

          allotted = remaining(approval, size_now: size_now)
          data["runs"] << { "id" => run_id, "pid" => pid, "started_at" => now.iso8601,
                            "allotted" => allotted.to_h.transform_keys(&:to_s), "start_size" => size_now,
                            "spent_seconds" => nil, "spent_bytes" => nil, "passages" => nil,
                            "ended_at" => nil, "ending" => nil }
        end
        allotted
      end

      # A live run's consumption so far; returns the approval as written
      # (the guard reads a revocation off it).
      def progress!(ref, run_id:, seconds:, bytes:)
        data = locked(find!(ref).id) do |fields|
          entry = entry!(fields, run_id)
          entry.merge!("spent_seconds" => seconds.to_f, "spent_bytes" => bytes&.to_i)
        end
        from_data(data, nil)
      end

      # A run's end and what it consumed (+passages+ nil = unknown,
      # charged its whole allotment).
      def end_run!(ref, run_id:, ending:, seconds:, bytes:, passages:)
        locked(find!(ref).id) do |data|
          entry = entry!(data, run_id)
          entry.merge!("spent_seconds" => seconds.to_f, "spent_bytes" => bytes&.to_i, "passages" => passages&.to_i,
                       "ended_at" => now.iso8601, "ending" => ending)
        end
      end

      # A COPY of the approvals carried to another box (Reconstruction::
      # Carry rewrites the copy through this verb): every run entry still
      # open there belongs to a process on the origin box, so it is closed
      # "carried" — pid stripped, charged its last recorded time plus one
      # progress interval (the died-run charge: the allotment it used up to
      # the copy is never given back), ended at its start plus that charge
      # (a repeated copy writes the same bytes). The terms themselves — the
      # kind, scope, limits, the owner's words, every earlier run's
      # consumption — travel unchanged, so the destination's starts are
      # held to what is left. Returns the ids of the approvals it rewrote.
      def carry_open_runs!
        all.filter_map do |approval|
          next if approval.runs.all?(&:ended?)

          locked(approval.id) do |data|
            data["runs"].each do |raw|
              next unless raw["ended_at"].nil?

              seconds = raw["spent_seconds"].to_f + TICK
              started = time(raw["started_at"]) || Time.at(0).utc
              raw.merge!("pid" => nil, "spent_seconds" => seconds, "ended_at" => (started + seconds).iso8601,
                         "ending" => "carried")
            end
          end
          approval.id
        end
      end

      private

      def now = @now.call.utc

      def validate!(kind, scope, limits, words)
        meters = SUPPORTED[kind] or
          raise Refused, "#{kind} is not a kind the loop may be approved to start (#{SUPPORTED.keys.join(', ')})"
        raise Refused, "an approval names its scope" if scope.to_s.strip.empty?
        raise Refused, "an approval needs the owner's words (--words \"...\")" if words.to_s.strip.empty?
        raise Refused, "an approval names no limit — give --hours, --passages, --bytes and/or --share PCT --of WHOLE" if
          limits.none?

        %w[hours passages bytes].each do |meter|
          value = limits.public_send(meter)
          next if value.nil?
          raise Refused, "a #{kind} run meters #{meters.join(', ')} only — no #{meter} limit" unless
            meters.include?(meter)
          raise Refused, "--#{meter} must be positive" unless value.positive?
        end
        validate_share!(kind, limits) if limits.share?
      end

      def validate_share!(kind, limits)
        wholes = WHOLES[kind] or raise Refused, "#{kind} has no measurable whole for a share — give an absolute limit"
        raise Refused, "a share needs its whole (--of #{wholes.keys.join('|')})" if limits.share_of.to_s.empty?
        unless wholes.key?(limits.share_of)
          raise Refused, "#{kind} measures the share of: #{wholes.keys.join(', ')} (not #{limits.share_of.inspect})"
        end
        return if limits.share_percent.positive? && limits.share_percent <= 100

        raise Refused, "--share must be a percent in (0, 100]"
      end

      # [seconds, passages, bytes] one entry is charged.
      def charge(entry, size_now)
        allotted = entry.allotted
        passages = entry.passages || allotted&.passages.to_i
        if entry.ended?
          [entry.spent_seconds.to_f, passages, entry.spent_bytes.to_i]
        elsif @alive.call(entry.pid)
          [[now - entry.started_at, entry.spent_seconds.to_f].max, allotted&.passages.to_i, entry.spent_bytes.to_i]
        else
          died_charge(entry, size_now)
        end
      end

      def died_charge(entry, size_now)
        growth = size_now && entry.start_size ? size_now - entry.start_size : 0
        [entry.spent_seconds.to_f + TICK, entry.passages || entry.allotted&.passages.to_i,
         [entry.spent_bytes.to_i, growth].max]
      end

      def settle_died!(data, size_now)
        data["runs"].each do |raw|
          entry = entry_from(raw)
          next if entry.ended? || @alive.call(entry.pid)

          seconds, passages, bytes = died_charge(entry, size_now)
          raw.merge!("spent_seconds" => seconds, "spent_bytes" => bytes, "passages" => passages,
                     "ended_at" => now.iso8601, "ending" => "died")
        end
      end

      def spent_line(approval, meter, size_now)
        used = consumed(approval, size_now: size_now)
        case meter
        when "hours"
          "#{Nabu::Eta.format_seconds(used.seconds)} of #{Nabu::Eta.format_seconds(approval.limits.hours * 3600)}"
        when "passages" then "#{Nabu::Eta.commas(used.passages)} of #{Nabu::Eta.commas(approval.passage_limit)}"
        else "#{Nabu::Eta.commas(used.bytes)} of #{Nabu::Eta.commas(approval.limits.bytes)} bytes"
        end
      end

      def entry!(data, run_id)
        data["runs"].find { |raw| raw["id"] == run_id } or
          raise Error, "approval #{data['id']}: no run #{run_id} recorded under it"
      end

      def token(scope)
        text = scope.to_s.downcase.gsub(/[^a-z0-9]+/, "-").gsub(/\A-+|-+\z/, "")
        text.empty? ? "none" : text
      end

      def path_for(id) = File.join(@dir, "#{id}.yml")

      def fresh_id(base)
        id = base
        serial = 1
        id = "#{base}-#{serial += 1}" while File.exist?(path_for(id))
        id
      end

      # Read-modify-write of one approval under an exclusive lock (the
      # owner's revoke and a runner's progress write never lose each
      # other's change); returns the data as written.
      def locked(id)
        FileUtils.mkdir_p(@dir)
        File.open(File.join(@dir, ".lock"), File::RDWR | File::CREAT, 0o644) do |lock|
          lock.flock(File::LOCK_EX)
          data = read_data(path_for(id))
          yield data
          write(id, data.except("format"))
          data
        end
      rescue SystemCallError, IOError => e
        raise Error, "run approval #{id}: #{e.class}: #{e.message}"
      end

      def write(id, data)
        FileUtils.mkdir_p(@dir)
        path = path_for(id)
        tmp = "#{path}.#{Process.pid}.tmp"
        File.write(tmp, YAML.dump(data.merge("format" => FORMAT)))
        File.rename(tmp, path)
      rescue SystemCallError, IOError => e
        FileUtils.rm_f(tmp) if tmp
        raise Error, "run approval #{id}: #{e.class}: #{e.message}"
      end

      def read_data(path)
        data = YAML.safe_load_file(path)
        raise Error, "run approval #{path}: not a mapping" unless data.is_a?(Hash)

        data["runs"] ||= []
        data
      rescue Psych::Exception, SystemCallError, IOError => e
        raise Error, "run approval #{path}: #{e.class}: #{e.message}"
      end

      def load(path) = from_data(read_data(path), path)

      def from_data(data, path)
        whole = data["whole"] && Whole.new(name: data["whole"]["name"], value: data["whole"]["value"].to_i,
                                           measured_at: time(data["whole"]["measured_at"]), run: data["whole"]["run"])
        Approval.new(id: data.fetch("id"), kind: data["kind"], scope: data["scope"],
                     limits: Limits.from_h(data["limits"]), price_seconds: data["price_seconds"],
                     price_note: data["price_note"], words: data["words"], approved_at: time(data["approved_at"]),
                     revoked_at: time(data["revoked_at"]), whole: whole,
                     runs: data["runs"].map { |raw| entry_from(raw) }, path: path || path_for(data.fetch("id")))
      rescue KeyError, ArgumentError, TypeError, NoMethodError => e
        raise Error, "run approval #{path}: #{e.class}: #{e.message}"
      end

      def entry_from(raw)
        allotted = raw["allotted"] && Budget.new(seconds: raw["allotted"]["seconds"],
                                                 passages: raw["allotted"]["passages"],
                                                 bytes: raw["allotted"]["bytes"])
        Entry.new(id: raw["id"], pid: raw["pid"], started_at: time(raw["started_at"]), allotted: allotted,
                  start_size: raw["start_size"], spent_seconds: raw["spent_seconds"], spent_bytes: raw["spent_bytes"],
                  passages: raw["passages"], ended_at: time(raw["ended_at"]), ending: raw["ending"])
      end

      def time(text) = text && Time.iso8601(text.to_s).utc

      # The runner's side of an approval: begun through #begin_run!, it
      # holds the run's allotment and is asked, often and cheaply, whether
      # the run must stop (#check: hours on every call; the store's bytes,
      # the progress write and a revocation once per TICK). A progress
      # write that fails stops the run — consumption that cannot be
      # recorded could let a restart exceed the approval.
      class Guard
        def self.begin!(approvals:, approval_id:, run_id:, pid:, size: nil, clock: MONOTONIC, tick: TICK)
          allotted = approvals.begin_run!(approval_id, run_id: run_id, pid: pid, size: size)
          new(approvals: approvals, approval_id: approvals.find!(approval_id).id, run_id: run_id,
              allotted: allotted, size: size, clock: clock, tick: tick)
        end

        def initialize(approvals:, approval_id:, run_id:, allotted:, size:, clock:, tick:)
          @approvals = approvals
          @approval_id = approval_id
          @run_id = run_id
          @allotted = allotted
          @size = size
          @clock = clock
          @tick = tick
          @started = clock.call
          @last_tick = @started
          @size0 = size&.call
          @bytes = 0
          @reason = nil
          @finished = false
        end

        attr_reader :allotted, :approval_id, :reason

        # The passages this run may process (nil = not limited).
        def passages = @allotted.passages&.floor

        # The seconds this run's hours allotment still leaves (nil = not
        # limited) — what a step the run would start must fit inside.
        def seconds_left
          return nil unless @allotted.seconds

          [@allotted.seconds - (@clock.call - @started), 0].max
        end

        # nil while the run may go on; else the one line naming the limit.
        def check
          return @reason if @reason

          now = @clock.call
          tick!(now - @started) if now - @last_tick >= @tick
          @reason = @reason || hours_reason(now - @started) || bytes_reason
        end

        def passages_reason(processed)
          return nil unless passages && processed >= passages

          "limit reached — passages: #{processed} of this run's #{passages} under approval #{@approval_id}"
        end

        # The run's end and its consumption (+passages+ nil = unknown).
        # Never raises: the run has already ended.
        def finish!(ending:, passages: nil)
          return if @finished

          @finished = true
          @bytes = measured_bytes if @size
          @approvals.end_run!(@approval_id, run_id: @run_id, ending: ending, seconds: @clock.call - @started,
                                            bytes: @size ? @bytes : nil, passages: passages)
        rescue Error => e
          warn("run approval: could not record the run's end (#{e.message})")
        end

        private

        def tick!(elapsed)
          @last_tick = @clock.call
          @bytes = measured_bytes if @size
          approval = @approvals.progress!(@approval_id, run_id: @run_id, seconds: elapsed, bytes: @size ? @bytes : nil)
          @reason = "approval #{@approval_id} was revoked — the run stops" if approval.revoked?
        rescue Error => e
          @reason = "the run's consumption could not be recorded under approval #{@approval_id} (#{e.message}) — " \
                    "the run stops"
        end

        def measured_bytes = [@size.call - @size0.to_i, 0].max

        def hours_reason(elapsed)
          return nil unless @allotted.seconds && elapsed >= @allotted.seconds

          "limit reached — hours: this run's #{Nabu::Eta.format_seconds(@allotted.seconds)} under approval " \
            "#{@approval_id} is spent"
        end

        def bytes_reason
          return nil unless @allotted.bytes && @bytes >= @allotted.bytes

          "limit reached — bytes: +#{@bytes} of this run's #{@allotted.bytes.to_i} under approval #{@approval_id}"
        end
      end
    end
  end
end
