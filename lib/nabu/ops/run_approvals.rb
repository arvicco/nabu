# frozen_string_literal: true

require "fileutils"
require "time"
require "yaml"

require_relative "../errors"
require_relative "../eta"
require_relative "../process_probe"

module Nabu
  module Ops
    # The RUN APPROVALS (architecture §20): the loop's numbered REQUESTS to
    # start a long run, the owner's answers, and the approvals in force the
    # loop may start — and restart if they died — without asking again.
    # One small YAML file per record under
    # local/config/run_approvals/<id>.yml (an owner ruling: instance state
    # beside grants.yml and the creep acceptances), and this class the ONE
    # gateway that writes them (the derivability writer census).
    #
    # A record carries a small sequential NUMBER (what the owner types:
    # `bin/nabu yes 3`), a run KIND and an exact SCOPE, its LIMITS, the
    # price computed when it was asked or approved, where it came from (the
    # loop or the owner, at a terminal or not, the date), the loop's one
    # line of reason (a request) or the owner's words (an approval), and
    # every run started under it with what each consumed. Its STATE:
    #
    #   waiting   the loop asked (#request!); no answer yet
    #   in force  the owner said yes (#answer_yes!) or approved it outright
    #             (#approve!)
    #   refused   the owner said no to a waiting request
    #   closed    it ended: its limit spent, the job it was for finished
    #             (never a STANDING approval's), handed back by the loop
    #             (#release!), cancelled by the owner (#answer_no!), or
    #             revoked (#revoke!)
    #
    # Limits are absolute (hours, passages, bytes — each only where the
    # kind's runner can meter it, SUPPORTED), a SHARE OF A WHOLE (percent of
    # a named, measurable whole — WHOLES; the whole is measured when the
    # first run under the approval starts and frozen there, so a restart
    # never re-bases it), or both, the tighter binding. A share is never an
    # overrun tolerance over a price.
    #
    # The limits are checked HERE, never left to the starter: #begin_run!
    # (under the file lock) settles any run that died, refuses beside a
    # live sibling, an approval not in force or a spent limit, and returns
    # the run's allotment — what is left of every limit after every earlier
    # run's consumption. Restarts therefore never add up to more than was
    # approved. The runner's Guard enforces the allotment while the run
    # runs and writes its consumption back (#progress!, #end_run!); the end
    # closes the approval when its limit is spent or its job finished.
    #
    # Conservative accounting where a number is unknown: a run still live
    # is charged its whole passages allotment; a run that died is charged
    # its last recorded time plus one progress interval (TICK), the
    # store's growth since its start when that is larger than its last
    # record, and its whole passages allotment unless it recorded a count.
    #
    # Only the owner — a command typed at a terminal (RunCards.started_by)
    # — answers, approves or revokes (OWNER_ONLY); the loop asks and hands
    # back, which can only reduce what it may do. FORMAT 2; a format-1
    # file (an approval written before requests existed) is read as an
    # approval in force carried over, numbered in date order, and rewritten
    # as format 2 at the next write. Under ops/, outside the derivation
    # fingerprint: nothing here shapes a derived row.
    class RunApprovals
      class Error < Nabu::Error; end
      # A rule says no: the line names the limit or the mismatch.
      class Refused < Nabu::Error; end

      DIRNAME = "run_approvals"
      # const: the record file format's version (2: numbers, requests, answers, closing)
      FORMAT = 2
      # The read marker `runs requests --mark` keeps: the owner's last look.
      MARK_FILE = "read.mark"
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
      OWNER_ONLY = "only the owner answers, approves or revokes — a command typed at a terminal; this one is the " \
                   "loop's (no terminal, or NABU_RUN_BY=loop)"
      STATES = ["waiting", "in force", "refused", "closed"].freeze
      MONOTONIC = -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }

      # What the owner wrote (or the loop asked). nil = that form is not used.
      Limits = Data.define(:hours, :passages, :bytes, :share_percent, :share_of) do
        def initialize(hours: nil, passages: nil, bytes: nil, share_percent: nil, share_of: nil)
          super(hours: hours&.to_f, passages: passages&.to_i, bytes: bytes&.to_i,
                share_percent: share_percent&.to_f, share_of: share_of&.to_s)
        end

        def self.from_h(hash) = new(**(hash || {}).transform_keys(&:to_sym).slice(*members))

        def to_h = members.to_h { |member| [member.to_s, public_send(member)] }

        def none? = hours.nil? && passages.nil? && bytes.nil? && share_percent.nil?

        def share? = !share_percent.nil?

        # These limits with every form +other+ gives replacing its own
        # (the owner's `yes N --hours H` over the loop's asked limits).
        def merge(other)
          given = other.to_h.compact
          given["share_of"] ||= share_of if given.key?("share_percent")
          Limits.from_h(to_h.merge(given))
        end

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

      # Where a record, an answer or a closing came from: +by+ owner or
      # loop, +terminal+ true / false / nil (not recorded — a format-1
      # file), +at+ the date and time, +carried+ a format-1 approval.
      Origin = Data.define(:by, :terminal, :at, :carried) do
        def self.from_h(hash)
          return nil if hash.nil?

          new(by: hash["by"], terminal: hash["terminal"], at: hash["at"] && Time.iso8601(hash["at"].to_s).utc,
              carried: hash["carried"] ? true : false)
        end

        # "the loop (no terminal) 2026-12-23" and the like.
        def describe
          where = { true => "at a terminal", false => "no terminal" }.fetch(terminal, "terminal not recorded")
          who = by == "loop" ? "the loop" : "the owner"
          "#{who} (#{where}) #{at&.utc&.strftime('%Y-%m-%d')}"
        end
      end

      # One run started under an approval and what it consumed.
      Entry = Data.define(:id, :pid, :started_at, :allotted, :start_size, :spent_seconds, :spent_bytes, :passages,
                          :ended_at, :ending) do
        def ended? = !ended_at.nil?
      end

      Approval = Data.define(:id, :number, :kind, :scope, :limits, :asked, :why, :price_seconds, :price_note,
                             :words, :standing, :origin, :requested_at, :approved_at, :answer, :refused_at,
                             :revoked_at, :closed_at, :closed_reason, :closed_note, :closed_by, :whole, :runs,
                             :path, :format) do
        def revoked? = !revoked_at.nil?
        def refused? = !refused_at.nil?
        def closed? = !closed_at.nil? || revoked?
        def ended? = closed? || refused?
        def waiting? = !ended? && approved_at.nil?
        def in_force? = !ended? && !approved_at.nil?
        def standing? = standing ? true : false
        def carried? = origin&.carried ? true : false

        def state
          return "refused" if refused?
          return "closed" if closed?

          waiting? ? "waiting" : "in force"
        end

        # When it stopped being waiting or in force (nil while it is).
        def ended_at = [closed_at, revoked_at, refused_at].compact.min

        # Why it closed, one phrase ("revoked" for a revocation).
        def closing = revoked? && closed_at.nil? ? "revoked by the owner" : closed_note.to_s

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

      # Write a new approval in force (no request before it); returns its
      # id. Refuses the loop, an unknown kind, missing words or limits, and
      # a limit the kind's runner cannot meter. +standing+: it does not
      # close when its job finishes. +terminal+: where it was typed.
      def approve!(kind:, scope:, limits:, words:, price_seconds:, price_note:, started_by:, terminal: nil,
                   standing: false)
        raise Refused, OWNER_ONLY unless started_by == "owner"

        validate!(kind, scope, limits, words)
        exclusive do
          at = now
          id = fresh_id("#{at.strftime('%Y%m%d')}-#{kind}-#{token(scope)}")
          write(id, record(id, kind, scope, limits, price_seconds, price_note)
                      .merge("words" => words.to_s, "standing" => standing ? true : false,
                             "origin" => origin_h(started_by, terminal), "approved_at" => at.iso8601))
          id
        end
      end

      def revoke!(ref, started_by:)
        raise Refused, OWNER_ONLY unless started_by == "owner"

        approval = find!(ref)
        locked(approval.id) do |data|
          raise Refused, "approval #{approval.id} is already revoked (#{data['revoked_at']})" if data["revoked_at"]

          record = from_data(data, nil)
          raise Refused, "#{label(record)} is #{record.state} — only an approval in force is revoked" unless
            record.in_force?

          data["revoked_at"] = now.iso8601
        end
        approval.id
      end

      # The owner's yes to a waiting request: in force with the limits it
      # asked, each form +limits+ gives (nil = none) replacing the asked
      # one; +standing+ marks it standing. Returns the approval as written.
      def answer_yes!(ref, started_by:, terminal:, limits: nil, standing: false, words: nil)
        raise Refused, OWNER_ONLY unless started_by == "owner"

        current = find!(ref)
        data = locked(current.id) do |fields|
          request = from_data(fields, nil)
          raise Refused, "#{label(request)} is #{request.state} — only a waiting request is answered yes" unless
            request.waiting?

          granted = limits ? request.limits.merge(limits) : request.limits
          validate!(request.kind, request.scope, granted, words || "yes")
          fields.merge!("limits" => granted.to_h, "approved_at" => now.iso8601, "standing" => standing ? true : false,
                        "words" => words, "answer" => answer_h("yes", started_by, terminal))
        end
        from_data(data, nil)
      end

      # The owner's no: a waiting request is REFUSED; an approval in force
      # is CANCELLED (closed — a live run under it stops at its next
      # progress check). Returns [the record as written, :refused or
      # :cancelled].
      def answer_no!(ref, started_by:, terminal:)
        raise Refused, OWNER_ONLY unless started_by == "owner"

        verb = nil
        data = locked(find!(ref).id) do |fields|
          record = from_data(fields, nil)
          answer = answer_h("no", started_by, terminal)
          if record.waiting?
            verb = :refused
            fields.merge!("refused_at" => now.iso8601, "answer" => answer)
          elsif record.in_force?
            verb = :cancelled
            close_fields!(fields, "cancelled", "cancelled by the owner (no #{record.number})", answer)
          else
            raise Refused, "#{label(record)} is already #{record.state} — nothing to answer no to"
          end
        end
        [from_data(data, nil), verb]
      end

      # -- the loop's verbs ------------------------------------------------------------

      # The loop's numbered request to start a run it holds no approval
      # for: the kind, the scope, the limits it asks, the price computed
      # now and its one line of reason. A waiting request of the same kind
      # and scope is returned instead of a second. Returns [record, new?].
      def request!(kind:, scope:, limits:, why:, price_seconds:, price_note:, terminal: false)
        validate!(kind, scope, limits, why, missing_words: "a request gives its one line of reason (--why \"...\")")
        exclusive do
          standing = all.find { |record| record.waiting? && record.kind == kind && record.scope == scope.to_s }
          next [standing, false] if standing

          at = now
          id = fresh_id("#{at.strftime('%Y%m%d')}-#{kind}-#{token(scope)}")
          write(id, record(id, kind, scope, limits, price_seconds, price_note)
                      .merge("asked" => limits.to_h, "why" => one_line(why), "requested_at" => at.iso8601,
                             "origin" => origin_h("loop", terminal)))
          [find!(id), true]
        end
      end

      # Hand an approval in force back (anyone may: it only reduces): it
      # closes, and a live run under it stops at its next progress check.
      def release!(ref, started_by:, terminal:)
        data = locked(find!(ref).id) do |fields|
          record = from_data(fields, nil)
          raise Refused, "#{label(record)} is #{record.state} — only an approval in force is handed back" unless
            record.in_force?

          who = started_by == "owner" ? "the owner" : "the loop"
          close_fields!(fields, "released", "handed back by #{who} (runs release #{record.number})",
                        answer_h("release", started_by, terminal))
        end
        from_data(data, nil)
      end

      # The owner's read marker: "closed since the owner last looked"
      # counts from here. The command line writes it only for the owner.
      def mark_read!
        exclusive do
          path = File.join(@dir, MARK_FILE)
          tmp = "#{path}.#{Process.pid}.tmp"
          File.write(tmp, YAML.dump({ "at" => now.iso8601 }))
          File.rename(tmp, path)
        end
      rescue SystemCallError, IOError => e
        raise Error, "run approvals read marker: #{e.class}: #{e.message}"
      end

      # The marker's time, nil when none was written (or it is unreadable).
      def read_mark
        path = File.join(@dir, MARK_FILE)
        return nil unless File.file?(path)

        time(YAML.safe_load_file(path)&.fetch("at", nil))
      rescue Psych::Exception, SystemCallError, IOError, ArgumentError, TypeError, NoMethodError
        nil
      end

      # -- the reader ------------------------------------------------------------------

      # Every record, newest first. A format-1 file without a number reads
      # with the number the next write gives it (date order, after the
      # highest number written).
      def all
        records = Dir.glob(File.join(@dir, "*.yml")).map { |path| [path, read_data(path)] }
        numbers = numbering(records.map(&:last))
        records.map { |path, data| from_data(data, path, number: numbers[data["id"]]) }
               .sort_by { |a| [-(a.approved_at || a.requested_at).to_f, a.id] }
      end

      # The record whose number is +ref+ (all digits), or whose id is +ref+
      # or starts with it; nil when none. An exact id of a numbered file
      # is read alone (a runner's verbs never depend on the other files).
      def find(ref)
        alone = exact_record(ref)
        return alone if alone

        approvals = all
        return approvals.find { |approval| approval.number == ref.to_i } if ref.to_s.match?(/\A\d+\z/)

        exact = approvals.find { |approval| approval.id == ref }
        return exact if exact

        matches = approvals.select { |approval| approval.id.start_with?(ref.to_s) }
        raise Error, "#{matches.size} approvals match #{ref.inspect}: #{matches.map(&:id).join(', ')}" if
          matches.size > 1

        matches.first
      end

      def find!(ref) = find(ref) || raise(Refused, "no run request or approval matches #{ref.inspect}")

      # The approvals in force for exactly +kind+ and +scope+, newest first.
      def matching(kind:, scope:)
        all.select { |approval| approval.kind == kind && approval.scope == scope.to_s && approval.in_force? }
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
        return "#{label(approval)} was refused on #{day(approval.refused_at)}" if approval.refused?
        return "#{label(approval)} was closed on #{day(approval.closed_at)}: #{approval.closing}" if approval.closed?
        return "#{label(approval)} waits for the owner's answer" if approval.waiting?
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
      # live sibling, an approval not in force or a spent limit (a spent
      # one is closed then), record the run with its allotment (what is
      # left), and return that allotment (Budget). +size+: a callable
      # measuring the kind's store (bytes meter).
      def begin_run!(ref, run_id:, pid:, size: nil)
        size_now = size&.call
        allotted = nil
        spent = nil
        locked(find!(ref).id) do |data|
          settle_died!(data, size_now)
          approval = from_data(data, nil)
          live = live_entry(approval)
          raise Refused, "approval #{approval.id} already has a live run (#{live.id}, pid #{live.pid})" if live

          line = refusal(approval, size_now: size_now)
          if line && approval.in_force? && remaining(approval, size_now: size_now).spent
            spent = line
            close_fields!(data, "spent", spent_note(approval, size_now), nil)
            next
          end
          raise Refused, line if line

          allotted = remaining(approval, size_now: size_now)
          data["runs"] << { "id" => run_id, "pid" => pid, "started_at" => now.iso8601,
                            "allotted" => allotted.to_h.transform_keys(&:to_s), "start_size" => size_now,
                            "spent_seconds" => nil, "spent_bytes" => nil, "passages" => nil,
                            "ended_at" => nil, "ending" => nil }
        end
        raise Refused, spent if spent

        allotted
      end

      # A live run's consumption so far; returns the approval as written
      # (the guard reads a closing off it).
      def progress!(ref, run_id:, seconds:, bytes:)
        data = locked(find!(ref).id) do |fields|
          entry = entry!(fields, run_id)
          entry.merge!("spent_seconds" => seconds.to_f, "spent_bytes" => bytes&.to_i)
        end
        from_data(data, nil)
      end

      # A run's end and what it consumed (+passages+ nil = unknown,
      # charged its whole allotment). Then the approval closes by itself
      # when one of its limits is spent, or — +finished+, one line saying
      # what the run found finished — when the job it was for is done
      # (never a standing approval).
      def end_run!(ref, run_id:, ending:, seconds:, bytes:, passages:, finished: nil)
        locked(find!(ref).id) do |data|
          entry = entry!(data, run_id)
          entry.merge!("spent_seconds" => seconds.to_f, "spent_bytes" => bytes&.to_i, "passages" => passages&.to_i,
                       "ended_at" => now.iso8601, "ending" => ending)
          approval = from_data(data, nil)
          next unless approval.in_force?

          if remaining(approval).spent
            close_fields!(data, "spent", spent_note(approval, nil), nil)
          elsif finished && !approval.standing?
            close_fields!(data, "finished", "its job finished: #{one_line(finished)}", nil)
          end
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

      # "request 3" for a waiting or refused record, "approval 3" otherwise.
      def self.label(record)
        noun = record.waiting? || record.refused? ? "request" : "approval"
        "#{noun} #{record.number}"
      end

      private

      def label(record) = self.class.label(record)

      def now = @now.call.utc

      def day(time) = time&.utc&.strftime("%Y-%m-%d")

      def one_line(text) = text.to_s.lines.first.to_s.strip

      # A new record's common fields (no state yet).
      def record(id, kind, scope, limits, price_seconds, price_note)
        { "id" => id, "number" => next_number, "kind" => kind, "scope" => scope.to_s, "limits" => limits.to_h,
          "asked" => nil, "why" => nil, "price_seconds" => price_seconds&.to_f, "price_note" => price_note,
          "words" => nil, "standing" => false, "origin" => nil, "requested_at" => nil, "approved_at" => nil,
          "answer" => nil, "refused_at" => nil, "revoked_at" => nil, "closed_at" => nil, "closed_reason" => nil,
          "closed_note" => nil, "whole" => nil, "runs" => [] }
      end

      def origin_h(by, terminal) = { "by" => by, "terminal" => terminal, "at" => now.iso8601 }

      def answer_h(verb, by, terminal) = origin_h(by, terminal).merge("verb" => verb)

      def close_fields!(fields, reason, note, origin)
        fields.merge!("closed_at" => now.iso8601, "closed_reason" => reason, "closed_note" => note)
        fields["closed_by"] = origin if origin
        fields
      end

      def spent_note(approval, size_now)
        meter, = remaining(approval, size_now: size_now).spent
        "its #{meter} limit is spent (#{spent_line(approval, meter, size_now)})"
      end

      def validate!(kind, scope, limits, words, missing_words: "an approval needs the owner's words (--words \"...\")")
        meters = SUPPORTED[kind] or
          raise Refused, "#{kind} is not a kind the loop may be approved to start (#{SUPPORTED.keys.join(', ')})"
        raise Refused, "an approval names its scope" if scope.to_s.strip.empty?
        raise Refused, missing_words if words.to_s.strip.empty?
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

      # The number a new record takes: one past the highest on file
      # (a format-1 file counts with the number it reads with).
      def next_number
        datas = readable_datas
        (numbering(datas).values.max || 0) + 1
      end

      # id → number for every record: its own number, else (a format-1
      # file) one past the highest written, in the order of approval date.
      def numbering(datas)
        numbers = datas.to_h { |data| [data["id"], data["number"]&.to_i] }
        top = numbers.values.compact.max || 0
        datas.reject { |data| data["number"] }.sort_by { |data| [data["approved_at"].to_s, data["id"].to_s] }
                                              .each do |data|
          numbers[data["id"]] =
            top += 1
        end
        numbers
      end

      # The record +ref+ names exactly by id when its file carries its
      # number (format 2); nil otherwise (the caller reads them all).
      def exact_record(ref)
        return nil if ref.to_s.match?(/\A\d+\z/) || ref.to_s.include?("/")

        path = path_for(ref)
        return nil unless File.file?(path)

        data = read_data(path)
        data["number"] && data["id"] == ref ? from_data(data, path) : nil
      end

      # Every record file that parses, with an id. An unreadable one is
      # skipped here — it must never block the writes of the others (a
      # live run's progress write); the reader (#all) still names it.
      def readable_datas
        Dir.glob(File.join(@dir, "*.yml")).filter_map do |path|
          data = read_data(path)
          data if data["id"]
        rescue Error
          nil
        end
      end

      # Every format-1 file rewritten as format 2: its number (date
      # order), and its origin marked carried over (the owner's approve;
      # whether at a terminal was not recorded). Called under the lock
      # before any write, so a number is never given twice.
      def migrate!
        datas = readable_datas
        return if datas.all? { |data| data["number"] }

        numbers = numbering(datas)
        datas.each do |data|
          next if data["number"]

          origin = { "by" => "owner", "terminal" => nil, "at" => data["approved_at"], "carried" => true }
          write(data["id"], data.except("format").merge("number" => numbers[data["id"]], "origin" => origin,
                                                        "standing" => false))
        end
      end

      # The directory's exclusive lock around +block+ (format-1 files
      # migrated first); returns the block's value.
      def exclusive
        FileUtils.mkdir_p(@dir)
        File.open(File.join(@dir, ".lock"), File::RDWR | File::CREAT, 0o644) do |lock|
          lock.flock(File::LOCK_EX)
          migrate!
          yield
        end
      rescue SystemCallError, IOError => e
        raise Error, "run approvals: #{e.class}: #{e.message}"
      end

      # Read-modify-write of one record under the exclusive lock (the
      # owner's answer and a runner's progress write never lose each
      # other's change); returns the data as written. A raise inside the
      # block writes nothing.
      def locked(id)
        exclusive do
          data = read_data(path_for(id))
          yield data
          write(id, data.except("format"))
          data
        end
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

      # A record as read. A format-1 file (no "format", or 1) is an
      # approval in force carried over: the owner's `runs approve`, the
      # terminal not recorded. +number+: the number it reads with when the
      # file carries none.
      def from_data(data, path, number: nil)
        whole = data["whole"] && Whole.new(name: data["whole"]["name"], value: data["whole"]["value"].to_i,
                                           measured_at: time(data["whole"]["measured_at"]), run: data["whole"]["run"])
        version = (data["format"] || 1).to_i
        origin = data["origin"] ||
                 { "by" => "owner", "terminal" => nil, "at" => data["approved_at"], "carried" => true }
        Approval.new(id: data.fetch("id"), number: data["number"]&.to_i || number, kind: data["kind"],
                     scope: data["scope"], limits: Limits.from_h(data["limits"]),
                     asked: data["asked"] && Limits.from_h(data["asked"]), why: data["why"],
                     price_seconds: data["price_seconds"], price_note: data["price_note"], words: data["words"],
                     standing: data["standing"] ? true : false, origin: Origin.from_h(origin),
                     requested_at: time(data["requested_at"]), approved_at: time(data["approved_at"]),
                     answer: data["answer"], refused_at: time(data["refused_at"]),
                     revoked_at: time(data["revoked_at"]), closed_at: time(data["closed_at"]),
                     closed_reason: data["closed_reason"], closed_note: data["closed_note"],
                     closed_by: data["closed_by"], whole: whole,
                     runs: data["runs"].map { |raw| entry_from(raw) }, path: path || path_for(data.fetch("id")),
                     format: version)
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
        # +finished+: one line saying the job the approval was for is done
        # (the runner's own judgment per kind), nil when it is not — the
        # approval then closes unless standing. Never raises: the run has
        # already ended.
        def finish!(ending:, passages: nil, finished: nil)
          return if @finished

          @finished = true
          @bytes = measured_bytes if @size
          @approvals.end_run!(@approval_id, run_id: @run_id, ending: ending, seconds: @clock.call - @started,
                                            bytes: @size ? @bytes : nil, passages: passages, finished: finished)
        rescue Error => e
          warn("run approval: could not record the run's end (#{e.message})")
        end

        private

        def tick!(elapsed)
          @last_tick = @clock.call
          @bytes = measured_bytes if @size
          approval = @approvals.progress!(@approval_id, run_id: @run_id, seconds: elapsed, bytes: @size ? @bytes : nil)
          @reason = closed_reason(approval)
        rescue Error => e
          @reason = "the run's consumption could not be recorded under approval #{@approval_id} (#{e.message}) — " \
                    "the run stops"
        end

        def measured_bytes = [@size.call - @size0.to_i, 0].max

        # The stop line of an approval that ended while its run ran (a
        # revocation, the owner's no, the loop's hand-back); nil otherwise.
        def closed_reason(approval)
          return nil unless approval.ended?
          return "approval #{@approval_id} was revoked — the run stops" if approval.revoked?

          "approval #{@approval_id} was closed (#{approval.closing}) — the run stops"
        end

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
