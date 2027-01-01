# frozen_string_literal: true

require "fileutils"
require "time"
require "yaml"

require_relative "../config"
require_relative "../errors"
require_relative "../eta"
require_relative "../process_probe"
require_relative "detached_spawn"

module Nabu
  module Ops
    # The RUN REQUESTS (architecture §20): the loop asking the owner before
    # it starts one long job on the library, the owner's answer, the runs
    # the job took and how it ended. One small YAML file per request — a
    # CARD — under local/config/run_requests/<name>.yml (instance state:
    # owner answers beside grants.yml and the creep acceptances), and this
    # class the ONE gateway that writes them (the derivability writer
    # census). The class keeps its older name so the runners' requires
    # stand; what it writes is format 3.
    #
    # A card carries its NAME (what the owner types: `bin/nabu yes skvr`;
    # a load is named by its source, any other kind "<kind>-<scope>", a
    # name taken before gets -2, -3 — names never move to another card), a
    # NUMBER (counted on; the numbers of the first sixteen survive only as
    # "earlier number N"), the KIND and exact SCOPE, what the job is, why it
    # is asked, what it changes, its estimate and the basis of it, the
    # limit at which it is stopped and why there, what yes and no do, what
    # follows by itself, who asked and when, the answer, every run the job
    # took, and — once ended — its OUTCOME. Four STATES, seven OUTCOMES:
    #
    #   asked     the loop asked (#request!); no answer yet
    #   answered  the owner said yes (#answer_yes!); no run has begun
    #   running   a run began under it (#begin_run!); a run that died may
    #             be restarted under it, charged as before
    #   ended     succeeded · failed · stopped (the run's own end,
    #             #end_run!) · refused (no to an asked card) · cancelled
    #             (no to an answered or running card) · withdrawn (the
    #             loop or the owner, #withdraw! — it only reduces) ·
    #             expired (asked and unanswered at a gate, #gate!)
    #
    # A request is ONE job: any end of a run but a death ends the card, so
    # nothing lingers "in force" past its job.
    #
    # Limits: the hours limit is +limit_seconds+ (the owner's yes may give
    # another, answer.limit_given); passages, bytes and a share of a
    # measured whole ride the optional +limits+ map for the kinds whose
    # runner meters them (SUPPORTED, WHOLES). The limits are checked HERE:
    # #begin_run! (under the file lock) settles any run that died, refuses
    # beside a live sibling, on a card not answered or running, or on a
    # spent limit, and returns the run's allotment — what is left after
    # every earlier run. The runner's Guard enforces it and writes the
    # consumption back (#progress!, #end_run!).
    #
    # Conservative accounting where a number is unknown: a run still live
    # is charged its whole passages allotment; a run that died is charged
    # its last recorded time plus one progress interval (TICK), the
    # store's growth since its start when larger, and its whole passages
    # allotment unless it recorded a count.
    #
    # Only the owner — a command typed at a terminal (RunCards.started_by)
    # — answers (OWNER_ONLY); withdraw and gate are anyone's (they only
    # reduce). Every write that changes a state re-renders the register
    # (RunRequests#render) at the path the settings overlay names under
    # SETTING, under the same lock; no path set = no render, said in one
    # line. Under ops/, outside the derivation fingerprint: nothing here
    # shapes a derived row.
    class RunApprovals
      class Error < Nabu::Error; end
      # A rule says no: the line names the field, the limit or the state.
      class Refused < Nabu::Error; end

      DIRNAME = "run_requests"
      # const: the card file format's version (3: names, four states, seven outcomes)
      FORMAT = 3
      # The gate mark `requests gate` writes: {at, tally_seconds}.
      GATE_FILE = "gate.yml"
      # The settings overlay's key naming the register file.
      SETTING = %w[boards run_requests].freeze
      # The meters each kind's runner can enforce while it runs.
      SUPPORTED = {
        "crawl" => %w[hours], "load" => %w[hours], "embed" => %w[hours passages bytes],
        "lemma" => %w[hours passages bytes], "reuse" => %w[hours bytes], "maintain" => %w[hours],
        "sync" => %w[hours], "index" => %w[hours]
      }.freeze
      # The measurable wholes a share may name, per kind, and the meter
      # the share bounds.
      WHOLES = { "embed" => { "unembedded" => "passages" } }.freeze
      # const: seconds between a guarded run's progress writes — also the
      # surcharge a died run pays on its last recorded time
      TICK = 60
      OWNER_ONLY = "only the owner answers — a command typed at a terminal; this one is the loop's (no terminal, " \
                   "or NABU_RUN_BY=loop)"
      STATES = %w[asked answered running ended].freeze
      OUTCOMES = %w[succeeded failed stopped refused cancelled expired withdrawn].freeze
      # The fields a card must carry (non-blank; estimate_seconds may be
      # nil only beside a basis saying why).
      REQUIRED = %w[id name number kind scope what why_asked changes estimate_seconds basis limit_seconds limit_reason
                    on_yes on_no follows asked priced].freeze
      # Every field of a card, in the order a file carries them.
      FIELDS = %w[id name number kind scope basket what why_asked changes estimate_seconds basis limit_seconds
                  limit_reason limits on_yes on_no follows queue_row decision asked answer priced whole runs ended_at
                  outcome outcome_note used result reconstructed sample].freeze
      NAME = /\A[a-z0-9][a-z0-9-]*\z/
      MONOTONIC = -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }

      # The limits a card holds a run to. nil = that form is not used.
      Limits = Data.define(:hours, :passages, :bytes, :share_percent, :share_of) do
        def initialize(hours: nil, passages: nil, bytes: nil, share_percent: nil, share_of: nil)
          super(hours: hours&.to_f, passages: passages&.to_i, bytes: bytes&.to_i,
                share_percent: share_percent&.to_f, share_of: share_of&.to_s)
        end

        def self.from_h(hash) = new(**(hash || {}).transform_keys(&:to_sym).slice(*members))

        def to_h = members.to_h { |member| [member.to_s, public_send(member)] }

        def none? = hours.nil? && passages.nil? && bytes.nil? && share_percent.nil?

        def share? = !share_percent.nil?

        # The meters other than hours, compact (the card's +limits+ map);
        # nil when there are none.
        def extra
          rest = to_h.except("hours").compact
          rest.empty? ? nil : rest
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

      # Who asked, or answered: +by+ owner or loop, +terminal+ true /
      # false / nil (not recorded), +at+ the time.
      Origin = Data.define(:by, :terminal, :at) do
        def self.from_h(hash)
          return nil if hash.nil?

          new(by: hash["by"], terminal: hash["terminal"], at: hash["at"] && Time.iso8601(hash["at"].to_s).utc)
        end

        def day = at&.utc&.strftime("%Y-%m-%d")
      end

      # One run the job took and what it consumed; +card+ the run card's
      # id, +log+ its log.
      Entry = Data.define(:id, :pid, :started_at, :allotted, :start_size, :spent_seconds, :spent_bytes, :passages,
                          :ended_at, :ending, :card, :log) do
        def ended? = !ended_at.nil?
      end

      # The answer: +verb+ (yes · no · approve, the last only on the cards
      # carried from the first approvals), who, where, when, the words,
      # and the limit the owner gave in place of the asked one (seconds).
      Answer = Data.define(:verb, :by, :terminal, :at, :words, :limit_given)

      Card = Data.define(:id, :name, :number, :kind, :scope, :basket, :what, :why_asked, :changes,
                         :estimate_seconds, :basis, :limit_seconds, :limit_reason, :extra_limits, :on_yes, :on_no,
                         :follows, :queue_row, :decision, :asked, :answer, :priced, :whole, :runs, :ended_at, :outcome,
                         :outcome_note, :used, :result, :reconstructed, :path, :sample) do
        # +sample+: a crawl request's wider sample before the read
        # (PacedCrawl::Sample#line), nil on every other card.
        def initialize(sample: nil, **rest) = super

        def ended? = !outcome.nil?
        def asked? = !ended? && answer.nil?
        def answered? = !ended? && !answer.nil? && runs.empty?
        def running? = !ended? && !answer.nil? && !runs.empty?
        # Answered or running: a run may begin (or begin again) under it.
        def in_force? = answered? || running?

        def state
          return "ended" if ended?
          return "asked" if asked?

          runs.empty? ? "answered" : "running"
        end

        # The hours limit in force: the owner's, else the asked one.
        def limit_in_force = answer&.limit_given || limit_seconds

        def limits
          Limits.from_h((extra_limits || {}).merge("hours" => limit_in_force && (limit_in_force / 3600.0)))
        end

        def whole_unmeasured? = limits.share? && whole.nil?

        # The passages limit in force: the absolute, the share of the
        # measured whole, or the tighter of the two; nil when neither.
        def passage_limit
          share = (limits.share_percent * whole.value / 100.0).floor if limits.share? && whole
          [limits.passages, share].compact.min
        end

        # The short title the register heads the card with: the head of
        # +what+, before its first parenthesis, colon or dash.
        def title
          head = what.to_s.split(/\s\(|:\s|\s—\s/).first.to_s.strip.delete_suffix(".")
          head.empty? ? "#{kind} #{scope}" : head.sub(/\A[A-Z](?=[a-z])/, &:downcase)
        end
      end

      Resolution = Data.define(:cards, :note, :basket)

      def self.dir(local_dir) = File.join(local_dir, "config", DIRNAME)

      # The register path the settings overlay of +local_dir+ names (a
      # relative one against the repository root); nil when it names none.
      def self.register_path(local_dir)
        value = Nabu::Config.local_settings(local_dir).dig(*SETTING)
        return nil if value.to_s.strip.empty?

        File.expand_path(value.to_s, DetachedSpawn::ROOT)
      end

      # The format-3 problems of one card as read (a Hash); [] = valid.
      def self.problems(data)
        return ["not a mapping"] unless data.is_a?(Hash)

        found = []
        found << "format #{data['format'].inspect}, not #{FORMAT}" unless data["format"] == FORMAT
        REQUIRED.each do |field|
          value = data[field]
          next if field == "estimate_seconds" && data.key?(field) && !data["basis"].to_s.strip.empty?

          found << "#{field} missing" if value.nil? || (value.respond_to?(:empty?) && value.empty?)
        end
        found << "name #{data['name'].inspect} is not a name" unless data["name"].to_s.match?(NAME)
        found << "outcome #{data['outcome'].inspect} is not one of the seven" if
          data["outcome"] && !OUTCOMES.include?(data["outcome"])
        found << "ended_at and outcome go together" if data["outcome"].nil? != data["ended_at"].nil?
        if data["asked"].is_a?(Hash) && !(data["asked"]["by"] && data["asked"]["at"])
          found << "asked carries no by and at"
        end
        found << "priced carries no at" if data["priced"].is_a?(Hash) && data["priced"]["at"].nil?
        found << "a run under no answer" if Array(data["runs"]).any? && data["answer"].nil?
        found
      end

      # +register+: the register file's path (nil: none), or :settings —
      # the path the settings overlay over this directory's local/ names.
      def initialize(dir:, now: -> { Time.now.utc }, alive: ProcessProbe.method(:alive?), register: :settings)
        @dir = dir
        @now = now
        @alive = alive
        @register = register
      end

      attr_reader :dir

      # -- the loop's verbs ------------------------------------------------------------

      # The loop's request to start a job over the line: every required
      # field (the refusal names the one missing). An open card (asked,
      # answered or running) of the same kind and scope is returned
      # instead of a second. +limits+: the meters other than hours, where
      # the kind meters them. Returns [card, new?].
      def request!(kind:, scope:, what:, follows:, why_asked:, changes:, estimate_seconds:, basis:, limit_seconds:,
                   limit_reason:, limits: nil, queue_row: nil, decision: nil, basket: nil, priced: nil,
                   terminal: false, by: "loop", sample: nil)
        fields = { "what" => what, "follows" => follows, "why_asked" => why_asked, "changes" => changes,
                   "basis" => basis, "limit_reason" => limit_reason }
        validate_request!(kind, scope, fields, estimate_seconds, limit_seconds, limits, basket)
        exclusive(render: true) do
          open = all.find { |card| !card.ended? && card.kind == kind && card.scope == scope.to_s }
          next [open, false] if open

          at = now
          name = fresh_name(name_base(kind, scope))
          data = blank(id: fresh_id("#{at.strftime('%Y%m%d')}-#{kind}-#{token(scope)}"), name: name, kind: kind,
                       scope: scope)
          data.merge!(fields.transform_values { |value| value.is_a?(String) ? one_line(value) : value })
          data.merge!("number" => next_number, "basket" => basket, "estimate_seconds" => estimate_seconds&.to_f,
                      "limit_seconds" => limit_seconds.to_f, "limits" => limits&.extra,
                      "on_yes" => self.class.on_yes(kind, scope), "on_no" => self.class.on_no(kind, queue_row),
                      "queue_row" => queue_row, "decision" => decision, "sample" => sample && one_line(sample),
                      "asked" => { "by" => by, "terminal" => terminal, "at" => at.iso8601 },
                      "priced" => priced || { "at" => at.iso8601, "rule_version" => nil, "under_line" => nil })
          write(name, data)
          [card_named(name), true]
        end
      end

      # Withdraw an asked or answered card (anyone may: it only reduces),
      # with the reason in words. Returns the card as written.
      def withdraw!(ref, reason:, started_by:, terminal:)
        raise Refused, "a withdrawal gives its reason (--reason \"...\")" if reason.to_s.strip.empty?

        data = locked(find!(ref).name, render: true) do |fields|
          card = card_from(fields)
          unless card.asked? || card.answered?
            raise Refused, "#{card.name} is #{describe_state(card)} — only an asked or answered request is withdrawn" \
                           "#{' (a running one stops with bin/nabu no NAME)' if card.running?}"
          end

          who = started_by == "owner" ? "the owner" : "the loop"
          end_fields!(fields, "withdrawn", "withdrawn by #{who}#{' at a terminal' if terminal}: #{one_line(reason)}")
        end
        card_from(data)
      end

      # A plain sync that did what an answered request of exactly +kind+
      # and +scope+ describes (the caller decides that) ends it succeeded,
      # +done+ naming the sync — no run began under it, so nothing is
      # charged. Asked cards wait for their answer, running ones for their
      # run. Anyone may (it only closes a job already done). Returns the
      # cards it ended.
      def close_by_sync!(kind:, scope:, done:)
        all.select { |card| card.kind == kind && card.scope == scope.to_s && card.answered? }.filter_map do |card|
          ended = false
          data = locked(card.name, render: -> { ended }) do |fields|
            next unless card_from(fields).answered?

            end_fields!(fields, "succeeded", "done by #{one_line(done)} (no run under the card)")
            write_used!(fields)
            ended = true
          end
          card_from(data) if ended
        end
      end

      # The gate: every asked card expires (the loop files it again or
      # drops it with a reason), and the gate mark is written — "ended
      # since the last gate" and the phase tally count from it.
      # +tally_seconds+: the closing phase's tally of longer jobs the loop
      # started unasked. Returns the cards it expired.
      def gate!(tally_seconds: 0)
        exclusive(render: true) do
          at = now
          expired = all.select(&:asked?).map do |card|
            data = read_data(path_for(card.name))
            end_fields!(data, "expired", "not answered by the gate of #{at.strftime('%Y-%m-%d')}")
            write(card.name, data)
            card_from(data)
          end
          write_gate!(at, tally_seconds)
          expired
        end
      end

      # The gate mark ({"at" => Time, "tally_seconds" => n}); nil when no
      # gate was marked (or the file is unreadable).
      def gate_mark
        path = File.join(@dir, GATE_FILE)
        return nil unless File.file?(path)

        data = YAML.safe_load_file(path)
        { "at" => time(data["at"]), "tally_seconds" => data["tally_seconds"].to_f }
      rescue Psych::Exception, SystemCallError, IOError, ArgumentError, TypeError, NoMethodError
        nil
      end

      # -- the owner's verbs ---------------------------------------------------------

      # The owner's yes to an asked card: answered, the answer stamped with
      # the words; each form +limits+ gives replaces the asked one (hours
      # into answer.limit_given). Returns the card as written.
      def answer_yes!(ref, started_by:, terminal:, limits: nil, words: nil)
        raise Refused, OWNER_ONLY unless started_by == "owner"

        current = find!(ref)
        data = locked(current.name, render: true) do |fields|
          card = card_from(fields)
          raise Refused, "#{card.name} is #{describe_state(card)} — only an asked request is answered yes" unless
            card.asked?

          given = limits unless limits.nil? || limits.none?
          if given
            merged = card.limits.with(**given.to_h.compact.transform_keys(&:to_sym))
            validate_limits!(card.kind, merged)
            fields["limits"] = merged.extra
          end
          fields["answer"] = answer_h("yes", started_by, terminal, words || "yes #{card.name}",
                                      given&.hours && (given.hours * 3600))
        end
        card_from(data)
      end

      # The owner's no: an asked card is REFUSED; an answered or running
      # one is CANCELLED (a live run under it stops at its next progress
      # check). Returns [the card as written, :refused or :cancelled].
      def answer_no!(ref, started_by:, terminal:, words: nil)
        raise Refused, OWNER_ONLY unless started_by == "owner"

        verb = nil
        data = locked(find!(ref).name, render: true) do |fields|
          card = card_from(fields)
          raise Refused, "#{card.name} is already #{describe_state(card)} — nothing to answer no to" if card.ended?

          said = words || "no #{card.name}"
          if card.asked?
            verb = :refused
            fields["answer"] = answer_h("no", started_by, terminal, said, nil)
            end_fields!(fields, "refused", "refused by the owner")
          else
            verb = :cancelled
            fields["answer"] = fields["answer"].merge("cancelled" => answer_h("no", started_by, terminal, said, nil))
            end_fields!(fields, "cancelled", "cancelled by the owner#{' while it ran' if card.running?}")
          end
        end
        [card_from(data), verb]
      end

      # -- the reader ------------------------------------------------------------------

      # Every card, newest asked first. A file that does not parse, or
      # not in format 3, raises naming it.
      def all
        cards = card_paths.map { |path| card_from(read_data(path), path) }
        cards.sort_by { |card| [-card.asked.at.to_f, card.name] }
      end

      # The card whose name, id or earlier number (all digits) is +ref+,
      # or whose id starts with it; nil when none.
      def find(ref)
        text = ref.to_s
        path = path_for(text)
        return card_from(read_data(path), path) if text.match?(NAME) && File.file?(path)

        cards = all
        return cards.find { |card| card.number == text.to_i } if text.match?(/\A\d+\z/)

        exact = cards.find { |card| card.id == text || card.name == text }
        return exact if exact

        matches = cards.select { |card| card.id.start_with?(text) }
        raise Error, "#{matches.size} run requests match #{text.inspect}: #{matches.map(&:name).join(', ')}" if
          matches.size > 1

        matches.first
      end

      def find!(ref) = find(ref) || raise(Refused, "no run request matches #{ref.inspect}")

      # What `yes X`, `no X` and `requests show X` mean by +ref+, over
      # the cards in +states+ (architecture §20): an earlier number (all
      # digits, for one release, the name printed back); the card named
      # exactly so; the one card of that base (X, X-2, X-3 …); a basket's
      # cards; else a refusal listing the candidates — never a guess.
      def resolve(ref, states: STATES)
        text = ref.to_s.strip
        cards = all
        fits = ->(card) { states.include?(card.state) }
        if text.match?(/\A\d+\z/)
          card = cards.find { |one| one.number == text.to_i } or raise Refused, "no run request was number #{text}"
          raise Refused, "#{card.name} (earlier number #{text}) is #{describe_state(card)}" unless fits.call(card)

          return Resolution.new(cards: [card], note: "(earlier number #{text} is #{card.name})", basket: nil)
        end

        exact = cards.find { |card| card.name == text && fits.call(card) }
        return Resolution.new(cards: [exact], note: nil, basket: nil) if exact

        based = cards.select { |card| card.name.match?(/\A#{Regexp.escape(text)}(-\d+)?\z/) }
        open = based.select(&fits)
        if open.size == 1
          note = open.first.name == text ? nil : "(the only open request for #{text})"
          return Resolution.new(cards: open, note: note, basket: nil)
        end

        items = cards.select { |card| card.basket == text && fits.call(card) }
        return Resolution.new(cards: items.sort_by(&:number), note: nil, basket: text) if items.any?

        raise Refused, "no request named #{text.inspect}" if based.empty?
        if open.empty?
          raise Refused, "#{based.map { |card| "#{card.name} is #{describe_state(card)}" }.join('; ')} — not a state " \
                         "this applies to"
        end

        raise Refused, "#{text.inspect} names #{open.size} requests — say which: " \
                       "#{open.map { |card| "#{card.name} (#{card.state})" }.join(', ')}"
      end

      # The cards a run of exactly +kind+ and +scope+ may begin under
      # (answered or running), newest first.
      def matching(kind:, scope:)
        all.select { |card| card.kind == kind && card.scope == scope.to_s && card.in_force? }
      end

      # What every run under +card+ has consumed (Budget-shaped, each
      # meter a number). +size_now+: the kind's store size now (a died
      # run's growth), nil when the kind has no bytes meter.
      def consumed(card, size_now: nil)
        totals = { seconds: 0.0, passages: 0, bytes: 0 }
        card.runs.each do |entry|
          seconds, passages, bytes = charge(entry, size_now)
          totals[:seconds] += seconds
          totals[:passages] += passages
          totals[:bytes] += bytes
        end
        Budget.new(**totals)
      end

      # What is left of every limit; nil on a meter the card does not
      # limit.
      def remaining(card, size_now: nil)
        used = consumed(card, size_now: size_now)
        limits = card.limits
        passages = card.passage_limit
        Budget.new(seconds: limits.hours && ((limits.hours * 3600) - used.seconds),
                   passages: passages && (passages - used.passages),
                   bytes: limits.bytes && (limits.bytes - used.bytes))
      end

      # The one line saying why +card+ admits no further run, nil when it
      # does (the start's pre-check and #begin_run! share it).
      def refusal(card, size_now: nil)
        return "#{card.name} ended on #{day(card.ended_at)}: #{card.outcome}" if card.ended?
        return "#{card.name} waits for the owner's answer" if card.asked?
        return "the share's whole (#{card.limits.share_of}) is not measured yet" if card.whole_unmeasured?

        meter, = remaining(card, size_now: size_now).spent
        return nil unless meter

        "#{card.name}: its #{meter} limit is spent (#{spent_line(card, meter, size_now)})"
      end

      def live_entry(card) = card.runs.find { |entry| !entry.ended? && @alive.call(entry.pid) }

      # Render the register now (the CLI's `requests render`); returns the
      # one line saying where, or why not.
      def render!
        exclusive { render_register }
      end

      # -- the runner's verbs ------------------------------------------------------------

      # The first start's measurement of the share's whole — written once;
      # a later call (a restart) leaves the frozen value alone.
      def record_whole!(ref, name:, value:, run:)
        locked(find!(ref).name) do |data|
          next if data["whole"]

          data["whole"] = { "name" => name, "value" => value.to_i, "measured_at" => now.iso8601, "run" => run }
        end
      end

      # Begin a run under the card: settle died runs, refuse beside a live
      # sibling, on a card not answered or running, or on a spent limit (a
      # spent one ends "stopped" then), record the run with its allotment
      # and return that allotment (Budget). +size+: a callable measuring
      # the kind's store (bytes meter). +log+: the run's log.
      def begin_run!(ref, run_id:, pid:, size: nil, log: nil)
        size_now = size&.call
        allotted = nil
        spent = nil
        first = false
        locked(find!(ref).name, render: -> { first }) do |data|
          settle_died!(data, size_now)
          card = card_from(data)
          live = live_entry(card)
          raise Refused, "#{card.name} already has a live run (#{live.id}, pid #{live.pid})" if live

          line = refusal(card, size_now: size_now)
          if line && card.in_force? && remaining(card, size_now: size_now).spent
            spent = line
            first = true
            end_fields!(data, "stopped", spent_note(card, size_now))
            write_used!(data)
            next
          end
          raise Refused, line if line

          first = card.answered?
          allotted = remaining(card, size_now: size_now)
          data["runs"] << { "id" => run_id, "pid" => pid, "started_at" => now.iso8601,
                            "allotted" => allotted.to_h.transform_keys(&:to_s), "start_size" => size_now,
                            "spent_seconds" => nil, "spent_bytes" => nil, "passages" => nil,
                            "ended_at" => nil, "ending" => nil, "card" => run_id, "log" => log }
        end
        raise Refused, spent if spent

        allotted
      end

      # A live run's consumption so far; returns the card as written (the
      # guard reads an end off it). Never renders (it writes every TICK).
      def progress!(ref, run_id:, seconds:, bytes:)
        data = locked(find!(ref).name) do |fields|
          entry = entry!(fields, run_id)
          entry.merge!("spent_seconds" => seconds.to_f, "spent_bytes" => bytes&.to_i)
        end
        card_from(data)
      end

      # A run's end and what it consumed (+passages+ nil = unknown,
      # charged its whole allotment) — and the card's end: stopped (the
      # run stopped: a limit, a stop), failed (exit status not zero),
      # succeeded (exit zero; a crawl only when +finished+ says its cone
      # is exhausted — short of it, stopped). +finished+: one line saying
      # the job is done, kept as the outcome note; +result+: the run
      # card's result line.
      def end_run!(ref, run_id:, ending:, seconds:, bytes:, passages:, finished: nil, exit_status: nil, result: nil)
        locked(find!(ref).name, render: true) do |data|
          entry = entry!(data, run_id)
          entry.merge!("spent_seconds" => seconds.to_f, "spent_bytes" => bytes&.to_i, "passages" => passages&.to_i,
                       "ended_at" => now.iso8601, "ending" => ending)
          data["result"] = one_line(result) if result
          card = card_from(data)
          unless card.ended?
            outcome = run_outcome(card.kind, ending, exit_status, finished)
            note = finished ? one_line(finished) : outcome_note(ending, outcome, result)
            end_fields!(data, outcome, note)
          end
          write_used!(data)
        end
      end

      # A COPY of the cards carried to another box (Reconstruction::Carry
      # rewrites the copy through this verb): every run entry still open
      # there belongs to a process on the origin box, so it is closed
      # "carried" — pid stripped, charged its last recorded time plus one
      # progress interval (the died-run charge), ended at its start plus
      # that charge (a repeated copy writes the same bytes). Returns the
      # ids of the cards it rewrote.
      def carry_open_runs!
        all.filter_map do |card|
          next if card.runs.all?(&:ended?)

          locked(card.name) do |data|
            data["runs"].each do |raw|
              next unless raw["ended_at"].nil?

              seconds = raw["spent_seconds"].to_f + TICK
              started = time(raw["started_at"]) || Time.at(0).utc
              raw.merge!("pid" => nil, "spent_seconds" => seconds, "ended_at" => (started + seconds).iso8601,
                         "ending" => "carried")
            end
          end
          card.id
        end
      end

      # Re-price the ASKED cards (`requests reprice`): +fields_by_name+
      # maps a card's name to the fields RunPricing.card_fields gave it
      # now (estimate_seconds, basis, changes — merged over the card's
      # own — limit_seconds, limit_reason, why_asked, priced). A card no
      # longer asked is left alone; nothing changes a state, withdraws or
      # starts. The limit a card carried at filing is kept under
      # +reconstructed+ when the rule replaces it. One render at the end.
      # Returns [the cards as written, the register line].
      def reprice!(fields_by_name)
        exclusive do
          cards = fields_by_name.filter_map do |name, fields|
            path = path_for(name)
            next unless File.file?(path)

            data = read_data(path)
            next unless card_from(data, path).asked?

            reprice_fields!(data, fields)
            write(name, data)
            card_from(data, path)
          end
          [cards, render_register]
        end
      end

      # The migration's one write: format-3 cards (Hashes) validated and
      # written whole, then the register rendered once. Refuses — writing
      # nothing — when any card is invalid. Returns [written names, the
      # register line].
      def import!(datas)
        bad = datas.filter_map do |data|
          found = self.class.problems(data.merge("format" => FORMAT))
          "#{data['name'] || data['id']}: #{found.join('; ')}" unless found.empty?
        end
        raise Error, "not written — #{bad.join(' · ')}" unless bad.empty?

        exclusive do
          datas.each { |data| write(data["name"], data) }
          [datas.map { |data| data["name"] }, render_register]
        end
      end

      # What yes does, per kind (the card's +on_yes+).
      def self.on_yes(kind, scope)
        start = case kind
                when "load" then "`sync #{scope} --parse-only`"
                when "sync" then "`sync #{scope} --accept-long`"
                when "crawl"
                  "the crawl of #{scope} at its declared pace (it fetches its list of pages first when none is held)"
                else "`#{kind} #{scope}`"
                end
        "starts at once: #{start}; the log path is printed; the alarm rings when it ends"
      end

      # What no does, per kind (the card's +on_no+).
      def self.on_no(kind, queue_row)
        base = case kind
               when "load" then "nothing runs; the source stays fetched and unloaded"
               when "crawl" then "nothing runs; the crawl stays where it stopped"
               else "nothing runs"
               end
        queue_row.to_s.strip.empty? ? base : "#{base}, on queue row #{queue_row}"
      end

      private

      def now = @now.call.utc

      def day(time) = time&.utc&.strftime("%Y-%m-%d")

      def one_line(text) = text.to_s.lines.first.to_s.strip

      def describe_state(card) = card.ended? ? "ended (#{card.outcome})" : card.state

      # A new card's fields, every one present (nil where not yet known).
      def blank(id:, name:, kind:, scope:)
        FIELDS.to_h { |field| [field, nil] }.merge("id" => id, "name" => name, "kind" => kind, "scope" => scope.to_s,
                                                   "runs" => [])
      end

      def reprice_fields!(data, fields)
        old_limit = data["limit_seconds"]
        old_reason = data["limit_reason"]
        changes = (data["changes"] || {}).merge(fields["changes"] || {})
        data.merge!(fields.slice("estimate_seconds", "basis", "limit_seconds", "limit_reason", "why_asked", "priced"))
        data["changes"] = changes
        return if old_limit.nil? || (old_limit.to_f - data["limit_seconds"].to_f).abs < 1
        return if Array(data["reconstructed"]).any? { |line| line.to_s.start_with?("limit at filing:") }

        data["reconstructed"] = Array(data["reconstructed"]) +
                                ["limit at filing: #{Nabu::Eta.format_seconds(old_limit.to_f)}, #{old_reason}"]
      end

      def answer_h(verb, by, terminal, words, limit_given)
        { "verb" => verb, "by" => by, "terminal" => terminal, "at" => now.iso8601, "words" => words,
          "limit_given" => limit_given&.to_f }
      end

      def end_fields!(fields, outcome, note)
        fields.merge!("ended_at" => now.iso8601, "outcome" => outcome, "outcome_note" => note)
      end

      # +used+: the seconds every run took, of the hours limit in force.
      def write_used!(data)
        card = card_from(data)
        data["used"] = { "seconds" => consumed(card).seconds.round(3), "of" => card.limit_in_force }
      end

      def run_outcome(kind, ending, exit_status, finished)
        return "stopped" if ending == "stopped"
        return "failed" if exit_status && !exit_status.to_i.zero?
        return "failed" if exit_status.nil? && finished.nil? && ending != "finished"
        return "stopped" if kind == "crawl" && finished.nil?

        "succeeded"
      end

      def outcome_note(ending, outcome, result)
        case outcome
        when "stopped" then ending == "stopped" ? "stopped: #{one_line(result).split(' — ').last}" : "ended short"
        when "failed" then "the run failed#{": #{one_line(result).split(' — ').last}" if result}"
        else one_line(result).split(" — ").last.to_s
        end
      end

      def spent_note(card, size_now)
        meter, = remaining(card, size_now: size_now).spent
        "its #{meter} limit is spent (#{spent_line(card, meter, size_now)})"
      end

      def validate_request!(kind, scope, fields, estimate_seconds, limit_seconds, limits, basket)
        meters = SUPPORTED[kind] or
          raise Refused, "#{kind} is not a kind the loop may ask to start (#{SUPPORTED.keys.join(', ')})"
        raise Refused, "a request names its scope" if scope.to_s.strip.empty?

        fields.each do |field, value|
          blank = value.nil? || (value.respond_to?(:empty?) && value.empty?) ||
                  (value.is_a?(String) && value.strip.empty?)
          raise Refused, "a request needs its #{field}" if blank
        end
        raise Refused, "a request needs its estimate_seconds (or a basis saying why there is none)" if
          estimate_seconds.nil? && fields["basis"].to_s.strip.empty?
        raise Refused, "a request needs its limit_seconds" if limit_seconds.nil?
        raise Refused, "the limit must be positive" unless limit_seconds.to_f.positive?
        raise Refused, "a basket's name is [a-z0-9-]+" if basket && !basket.to_s.match?(NAME)

        validate_limits!(kind, (limits || Limits.new).with(hours: limit_seconds.to_f / 3600), meters: meters)
      end

      def validate_limits!(kind, limits, meters: SUPPORTED.fetch(kind))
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

      def spent_line(card, meter, size_now)
        used = consumed(card, size_now: size_now)
        case meter
        when "hours"
          "#{Nabu::Eta.format_seconds(used.seconds)} of #{Nabu::Eta.format_seconds(card.limits.hours * 3600)}"
        when "passages" then "#{Nabu::Eta.commas(used.passages)} of #{Nabu::Eta.commas(card.passage_limit)}"
        else "#{Nabu::Eta.commas(used.bytes)} of #{Nabu::Eta.commas(card.limits.bytes)} bytes"
        end
      end

      def entry!(data, run_id)
        data["runs"].find { |raw| raw["id"] == run_id } or
          raise Error, "run request #{data['name']}: no run #{run_id} recorded under it"
      end

      def token(scope)
        text = scope.to_s.downcase.gsub(/[^a-z0-9]+/, "-").gsub(/\A-+|-+\z/, "")
        text.empty? ? "none" : text
      end

      # A load is named by its source; any other kind "<kind>-<scope>".
      def name_base(kind, scope) = kind == "load" ? token(scope) : "#{kind}-#{token(scope)}"

      def path_for(name) = File.join(@dir, "#{name}.yml")

      # The base, else base-2, base-3 … — a name once taken is never
      # given again (the folder keeps every card).
      def fresh_name(base)
        name = base
        serial = 1
        name = "#{base}-#{serial += 1}" while File.exist?(path_for(name))
        name
      end

      def fresh_id(base)
        taken = card_datas.to_set { |data| data["id"] }
        id = base
        serial = 1
        id = "#{base}-#{serial += 1}" while taken.include?(id)
        id
      end

      # One past the highest number on file.
      def next_number = (card_datas.filter_map { |data| data["number"]&.to_i }.max || 0) + 1

      # Every card file that parses (an unreadable one never blocks the
      # writes of the others; the reader #all still names it).
      def card_datas
        card_paths.filter_map do |path|
          read_data(path)
        rescue Error
          nil
        end
      end

      # Every card file (the gate mark is no card).
      def card_paths = Dir.glob(File.join(@dir, "*.yml")).reject { |path| File.basename(path) == GATE_FILE }

      def card_named(name) = card_from(read_data(path_for(name)), path_for(name))

      # The directory's exclusive lock around +block+; returns the block's
      # value. +render+ true (or a callable answering so after the block):
      # the register is re-rendered before the lock is let go.
      def exclusive(render: false)
        FileUtils.mkdir_p(@dir)
        File.open(File.join(@dir, ".lock"), File::RDWR | File::CREAT, 0o644) do |lock|
          lock.flock(File::LOCK_EX)
          value = yield
          render_register if render.respond_to?(:call) ? render.call : render
          value
        end
      rescue SystemCallError, IOError => e
        raise Error, "run requests: #{e.class}: #{e.message}"
      end

      # Read-modify-write of one card under the exclusive lock (the
      # owner's answer and a runner's progress write never lose each
      # other's change); returns the data as written. A raise inside the
      # block writes nothing. +render+: every state-changing verb renders.
      def locked(name, render: false, &block)
        exclusive(render: render) do
          data = read_data(path_for(name))
          block.call(data)
          write(name, data)
          data
        end
      end

      def write(name, data)
        FileUtils.mkdir_p(@dir)
        path = path_for(name)
        tmp = "#{path}.#{Process.pid}.tmp"
        ordered = FIELDS.to_h { |field| [field, data[field]] }
        File.write(tmp, YAML.dump(ordered.merge("format" => FORMAT)))
        File.rename(tmp, path)
      rescue SystemCallError, IOError => e
        FileUtils.rm_f(tmp) if tmp
        raise Error, "run request #{name}: #{e.class}: #{e.message}"
      end

      def write_gate!(at, tally_seconds)
        path = File.join(@dir, GATE_FILE)
        tmp = "#{path}.#{Process.pid}.tmp"
        File.write(tmp, YAML.dump({ "at" => at.iso8601, "tally_seconds" => tally_seconds.to_f }))
        File.rename(tmp, path)
      end

      def read_data(path)
        data = YAML.safe_load_file(path)
        raise Error, "run request #{path}: not a mapping" unless data.is_a?(Hash)

        data["runs"] ||= []
        data
      rescue Psych::Exception, SystemCallError, IOError => e
        raise Error, "run request #{path}: #{e.class}: #{e.message}"
      end

      # The register's text for +cards+ under the gate +mark+, with the
      # phase allowance used since it: what the register file holds and
      # what the board check compares it with.
      def register_text(cards, mark, today:)
        require_relative "run_requests"
        RunRequests.new(used_seconds: allowance_used(mark)).render(cards, gate: mark, today: today)
      end
      public :register_text

      # The register file, rendered from every card (RunRequests#render);
      # the one line saying where, or why not. Never raises: a failed
      # render is a warning and the write that asked for it stands
      # (boards:check re-renders a stale register).
      def render_register
        path = register_file
        return "register not rendered: no `#{SETTING.join('.')}` in the settings overlay" if path.nil?

        require_relative "run_requests"
        cards = all
        mark = gate_mark
        text = register_text(cards, mark, today: now.to_date)
        FileUtils.mkdir_p(File.dirname(path))
        tmp = "#{path}.#{Process.pid}.tmp"
        File.write(tmp, text)
        File.rename(tmp, path)
        counts = STATES.map { |state| "#{cards.count { |card| card.state == state }} #{state}" }
        "register rendered: #{path} (#{counts.join(' · ')})"
      rescue Nabu::Error, SystemCallError, IOError, Psych::Exception => e
        warn("run requests: the register could not be rendered (#{e.message})")
        "register not rendered: #{e.message}"
      end

      # The seconds of the phase allowance used: the loop's unasked starts
      # priced over the line since the gate mark (RunPricing.tally over the
      # run cards beside this directory). Read-only.
      def allowance_used(mark)
        require_relative "run_cards"
        require_relative "run_pricing"
        local_dir = File.expand_path("../..", @dir)
        cards = RunCards.new(dir: RunCards.dir(local_dir), alive: @alive).all
        RunPricing.tally(cards: cards, since: mark&.fetch("at", nil))
      end

      def register_file
        return @register unless @register == :settings

        self.class.register_path(File.expand_path("../..", @dir))
      end

      # A card as read; a file not in format 3 raises naming it (no older
      # shape is read: the migration converted every one).
      def card_from(data, path = nil)
        where = path || path_for(data["name"].to_s)
        unless data["format"].nil? || data["format"] == FORMAT
          raise Error, "run request #{where}: format #{data['format'].inspect}, not #{FORMAT} — " \
                       "bin/nabu requests migrate converts the older records"
        end

        Card.new(id: data.fetch("id"), name: data.fetch("name"), number: data["number"]&.to_i, kind: data["kind"],
                 scope: data["scope"].to_s, basket: data["basket"], what: data["what"], why_asked: data["why_asked"],
                 changes: data["changes"] || {}, estimate_seconds: data["estimate_seconds"], basis: data["basis"],
                 limit_seconds: data["limit_seconds"]&.to_f, limit_reason: data["limit_reason"],
                 extra_limits: data["limits"], on_yes: data["on_yes"], on_no: data["on_no"],
                 follows: data["follows"], queue_row: data["queue_row"], decision: data["decision"],
                 asked: Origin.from_h(data["asked"]), answer: answer_from(data["answer"]), priced: data["priced"],
                 whole: whole_from(data["whole"]), runs: data["runs"].map { |raw| entry_from(raw) },
                 ended_at: time(data["ended_at"]), outcome: data["outcome"], outcome_note: data["outcome_note"],
                 used: data["used"], result: data["result"], reconstructed: data["reconstructed"], path: where,
                 sample: data["sample"])
      rescue KeyError, ArgumentError, TypeError, NoMethodError => e
        raise Error, "run request #{where}: #{e.class}: #{e.message}"
      end

      def answer_from(raw)
        return nil if raw.nil?

        Answer.new(verb: raw["verb"], by: raw["by"], terminal: raw["terminal"], at: time(raw["at"]),
                   words: raw["words"], limit_given: raw["limit_given"]&.to_f)
      end

      def whole_from(raw)
        raw && Whole.new(name: raw["name"], value: raw["value"].to_i, measured_at: time(raw["measured_at"]),
                         run: raw["run"])
      end

      def entry_from(raw)
        allotted = raw["allotted"] && Budget.new(seconds: raw["allotted"]["seconds"],
                                                 passages: raw["allotted"]["passages"],
                                                 bytes: raw["allotted"]["bytes"])
        Entry.new(id: raw["id"], pid: raw["pid"], started_at: time(raw["started_at"]), allotted: allotted,
                  start_size: raw["start_size"], spent_seconds: raw["spent_seconds"], spent_bytes: raw["spent_bytes"],
                  passages: raw["passages"], ended_at: time(raw["ended_at"]), ending: raw["ending"],
                  card: raw["card"], log: raw["log"])
      end

      def time(text) = text && Time.iso8601(text.to_s).utc

      # The runner's side of a card: begun through #begin_run!, it holds
      # the run's allotment and is asked, often and cheaply, whether the
      # run must stop (#check: hours on every call; the store's bytes, the
      # progress write and the card's end once per TICK). A progress write
      # that fails stops the run — consumption that cannot be recorded
      # could let a restart exceed the limit.
      class Guard
        def self.begin!(approvals:, approval_id:, run_id:, pid:, size: nil, clock: MONOTONIC, tick: TICK, log: nil)
          allotted = approvals.begin_run!(approval_id, run_id: run_id, pid: pid, size: size, log: log)
          new(approvals: approvals, approval_id: approvals.find!(approval_id).name, run_id: run_id,
              allotted: allotted, size: size, clock: clock, tick: tick)
        end

        # The guard of a run the loop started without asking (the ask
        # rule let it through, RunPricing): the same stops at +allotted+,
        # over no card — it writes nothing, never ticks and records no end
        # (the run's own card carries its price and result).
        def self.transient(allotted:, clock: MONOTONIC)
          new(approvals: nil, approval_id: nil, run_id: nil, allotted: allotted, size: nil, clock: clock,
              tick: Float::INFINITY)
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

        def transient? = @approvals.nil?

        # What the run is held under, in words.
        def subject = transient? ? "the loop's own limit (3x its price)" : "request #{@approval_id}"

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

          "limit reached — passages: #{processed} of this run's #{passages} under #{subject}"
        end

        # The run's end and its consumption (+passages+ nil = unknown),
        # which ends the card (RunApprovals#end_run!): +exit_status+ and
        # +result+ (the run card's result line) decide and describe the
        # outcome; +finished+: one line saying the job is done. Never
        # raises: the run has already ended.
        def finish!(ending:, passages: nil, finished: nil, exit_status: nil, result: nil)
          return if @finished || transient?

          @finished = true
          @bytes = measured_bytes if @size
          @approvals.end_run!(@approval_id, run_id: @run_id, ending: ending, seconds: @clock.call - @started,
                                            bytes: @size ? @bytes : nil, passages: passages, finished: finished,
                                            exit_status: exit_status, result: result)
        rescue Error => e
          warn("run request: could not record the run's end (#{e.message})")
        end

        private

        def tick!(elapsed)
          @last_tick = @clock.call
          @bytes = measured_bytes if @size
          card = @approvals.progress!(@approval_id, run_id: @run_id, seconds: elapsed, bytes: @size ? @bytes : nil)
          @reason = ended_reason(card)
        rescue Error => e
          @reason = "the run's consumption could not be recorded under request #{@approval_id} (#{e.message}) — " \
                    "the run stops"
        end

        def measured_bytes = [@size.call - @size0.to_i, 0].max

        # The stop line of a card that ended while its run ran (the
        # owner's no, a withdrawal); nil otherwise.
        def ended_reason(card)
          return nil unless card.ended?

          "request #{@approval_id} ended (#{card.outcome}: #{card.outcome_note}) — the run stops"
        end

        def hours_reason(elapsed)
          return nil unless @allotted.seconds && elapsed >= @allotted.seconds

          "limit reached — hours: this run's #{Nabu::Eta.format_seconds(@allotted.seconds)} under #{subject} " \
            "is spent"
        end

        def bytes_reason
          return nil unless @allotted.bytes && @bytes >= @allotted.bytes

          "limit reached — bytes: +#{@bytes} of this run's #{@allotted.bytes.to_i} under #{subject}"
        end
      end
    end
  end
end
