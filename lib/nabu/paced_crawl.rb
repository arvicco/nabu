# frozen_string_literal: true

require "fileutils"
require "json"
require "time"

require_relative "errors"
require_relative "duration_format"
require_relative "dropped_wire"

module Nabu
  # The paced-crawl rail (architecture §19): the engine a multi-segment
  # source CONFIGURES instead of hand-rolling — a census universe crawled a
  # slice per sync, politely paced, resumable at the id grain, with every
  # terminal refusal ledgered so it is never asked again.
  #
  # The adapter supplies a Spec (the lane's knobs and declared schedule) and
  # three lambdas:
  #
  #   universe  -> the ordered census ids (Strings; order IS crawl order)
  #   held      -> id => true when the id's payload is already on disk
  #   fetch_one -> id => an Outcome (:ok / :denied / :empty / :timeout) with
  #                its evidence ({http_status:, body_head:}); :ok means the
  #                lambda stored the payload (held? turns true). One id
  #                upstream cannot serve now (:unserved — or a per-item
  #                5xx / 404 / unparsable body raised) is THE UNSERVED
  #                RULE's: asked once more, recorded with its status and
  #                date, the read goes on, asked again at the next engine's
  #                first slice. Anything else that is not a terminal answer
  #                (a 403 or 429 the lane leaves unmapped, network) RAISES —
  #                the crawl is resumable, the ledger already holds what the
  #                slice learned. Outcome.halt is the CLEAN STOP (a 429, a
  #                quota floor): the slice ends at once, the id stays
  #                selectable, the report classifies :clean_stop. A lane
  #                arming the outage breaker (Spec#outage_statuses) has
  #                those answers staged until upstream proves alive, and a
  #                run of outage_run of them classifies :outage_abort.
  #
  # The engine owns selection (universe − held − ledgered, order kept), the
  # slice loop under ONE budget (every id the slice asks for spends one unit,
  # whatever it answers — the budget bounds a slice's wall time, the
  # politeness unit; a refusal-burning slice is progress when the frontier
  # moves), pacing (delay between every two requests), the timeout policy
  # (attempts with doubling backoff, then the timeout class), the ledger
  # (atomic tmp+rename after every terminal answer, so a killed slice
  # resumes where it died; its on-disk shape is the Spec's codec, flat by
  # default) and the SLICE REPORT, printed on every path: the
  # reconciliation triple (census = held + ledgered + remaining, or a LOUD
  # mismatch), frontier position and movement, per-class deltas, refusal
  # evidence verbatim, requests/elapsed/pace, and on a zero-yield slice a
  # self-classification — all-refused (per-id refusals; the frontier moved
  # through a refusal stripe), upstream-refusing (the one held-id re-probe
  # was refused too — a wholesale block), cone-exhausted (an honest end) —
  # while selection-empty (nothing offered with ids remaining) and a frozen
  # frontier (an asked id still selectable afterwards) are bookkeeping bugs
  # and RAISE. THE BLOCK RULE: the re-probe also runs when a yielding slice
  # ends on a run of refusals, and a refused re-probe classes the slice
  # upstream-refusing whatever it yielded — its trailing run of refusals
  # (the whole slice when nothing answered) is handed back, unledgered, so
  # a whole-site block never costs the pages asked during it; refusals
  # while the re-probe answers stay ledgered. A 100%-refused slice spends
  # up to LOOKAHEAD_PROBES exponentially spaced probes past the frontier to
  # estimate the breakout.
  # Probes and the re-probe go through fetch_one and count in the request
  # tally, never against the slice budget; a probe's refusal is not ledgered
  # (the frontier reaches it in order).
  module PacedCrawl
    class Error < Nabu::Error; end
    # Selection offered nothing while the reconciliation says ids remain.
    class SelectionEmptyError < Error; end
    # An id the slice asked for is still selectable afterwards: the held?
    # oracle or the ledger is not recording outcomes (the frozen-frontier
    # signature — a slice that would re-offer the same ids forever).
    class FrozenFrontierError < Error; end

    STATUSES = %i[ok denied empty timeout halt unserved].freeze
    TERMINAL = %i[denied empty timeout].freeze
    # The ledger section the engine persists its last report into, beside
    # the classes (each an array of ids).
    LAST_SLICE = "last_slice"
    # The engine-owned ledger section recording the releases that ran
    # ({marker => {"at", "class", "released"}}), beside last_slice and
    # outside every codec.
    RELEASED = "released"
    # THE UNSERVED RULE — one item upstream cannot serve never stops a
    # read. An :unserved answer (fetch_one's own, or the engine's reading
    # of what fetch_one raised: a per-item HTTP 5xx, a 404/410 on a listed
    # id, a body that would not parse) is asked once more, then RECORDED
    # as not served — the engine-owned ledger section of this name,
    # {id => {"http_status", "at", "since", "note"}}, outside every codec
    # — and the read goes on. It is no verdict on the id: the first slice
    # of the next engine (the next sync, the next crawl run) asks every
    # recorded id again. What still stops the read: a refusal the lane
    # does not map (403, a challenge), a 429, any failure outside
    # fetch_one (the index or listing), UNSERVED_RUN unservable ids with
    # no live answer between them, more than UNSERVED_MAX fresh ones in
    # one slice — the last two as an outage abort, the run dropped
    # unrecorded.
    UNSERVED = "unserved"
    # const: unservable ids in a row (no live answer between) that stop a
    # slice — the run both paced readers mended before this rule used
    # (their outage_run, 3)
    UNSERVED_RUN = 3
    # const: more fresh unservable ids than this in one slice stop it —
    # the site or the fetcher is at fault, not the items (the aligned
    # Buddhist texts' reader's bound, 5)
    UNSERVED_MAX = 5
    # const: the HTTP statuses that, raised from fetch_one, mean "this one
    # item cannot be served now" (a server error building that page, a
    # listed id the server does not find) — never 403/429, which refuse
    UNSERVED_HTTP = [404, 410, *(500..599)].freeze
    # RedirectFollow's words for a status outside +accept+ ("HTTP 500 for
    # <url>"), wherever a lane's message wraps them.
    HTTP_ANSWER = /\bHTTP (\d{3}) for \S/

    # The status an error raised from fetch_one names, when it is one of
    # UNSERVED_HTTP (nil otherwise: the error stops the read).
    def self.unservable_status(error)
      return nil unless error.is_a?(Nabu::FetchError)

      code = error.message[HTTP_ANSWER, 1]&.to_i
      code if UNSERVED_HTTP.include?(code)
    end

    # Is +error+ (a fetch error a lane's transport raised) a dropped or
    # stalled wire — a timeout, a reset, a stream cut short (the one shared
    # rule, Nabu::DroppedWire)? Such an error is a dropped answer, not an
    # answer about the id: the lane returns the :timeout outcome and the
    # engine asks again with its doubling backoff.
    def self.dropped_wire?(error) = DroppedWire.fetch_error?(error)

    # The :timeout outcome for +error+ when it is a dropped wire; anything
    # else (a refused connection, a certificate that fails verification, an
    # answer the lane left unmapped) is raised again, unchanged, and stops
    # the read. Every paced lane's fetch arm rescues its fetch error here.
    def self.timeout_outcome(error)
      raise error unless dropped_wire?(error)

      Outcome.new(status: :timeout, evidence: { body_head: body_head(error.message) })
    end
    REFUSAL_SAMPLES = 3
    LOOKAHEAD_PROBES = 6
    BODY_HEAD_BYTES = 80
    PROGRESS_EVERY = 50

    # The first bytes of an upstream answer, as quotable evidence: valid
    # UTF-8, whitespace collapsed, at most BODY_HEAD_BYTES bytes.
    def self.body_head(body)
      head = body.to_s.byteslice(0, BODY_HEAD_BYTES).to_s.dup.force_encoding(Encoding::UTF_8)
      head.scrub("").gsub(/\s+/, " ").strip
    end

    # The default ledger codec: the mold's flat shape — one sorted array of
    # ids per class at the top level. A codec maps the on-disk document to
    # {class name => Set of id Strings} (#load) and back (#dump), where +raw+
    # is the previous on-disk document ({} when absent or unreadable) minus
    # the engine-owned last_slice. Every section the codec does not own
    # passes through #dump. The flat codec owns the class keys it is handed;
    # a foreign top-level container (a "pages" map, an array from a class
    # the lane no longer declares) passes through verbatim, while a bare
    # top-level scalar is not a section and is dropped — the shape every
    # flat ledger has had since the rail began.
    module FlatCodec
      def self.load(raw)
        raw.reject { |_key, value| value.is_a?(Hash) }.transform_values { |ids| Array(ids).to_set(&:to_s) }
      end

      def self.dump(classes, raw)
        doc = classes.transform_values { |ids| ids.to_a.sort }
        raw.each do |key, value|
          doc[key] = value if !doc.key?(key) && (value.is_a?(Hash) || value.is_a?(Array))
        end
        doc
      end
    end
    FLAT_CODEC = FlatCodec

    # When a long-running crawl loads between slices: the source's unloaded
    # backlog (Ops::LoadBacklog) at least max(+min_payloads+, +share+ × the
    # held count its last load read) AND at least +min_interval+ seconds
    # since that load began (and since the run's own last try).
    #
    # Why that shape: a load re-parses the WHOLE source, so its cost grows
    # with what is held. A count-only threshold would reload a big source
    # again and again for a sliver of new text; the share makes every load
    # read at least that fraction more than the last, so the re-parse work
    # of all loads together stays within a constant factor of one final
    # load (a geometric series: 1/share + 1 — 5× at a quarter). The floor
    # keeps a small source from loading after every slice, and the
    # interval caps the share of wall time a long crawl spends paused in
    # its own loads (a half-hour load at most every six hours) — and keeps
    # an upper-bound measure (LoadBacklog: no held count from before the
    # last load) from asking twice in a row.
    LoadRule = Data.define(:min_payloads, :share, :min_interval) do
      def initialize(min_payloads:, share:, min_interval:)
        raise ArgumentError, "min_payloads must be a positive Integer" unless
          min_payloads.is_a?(Integer) && min_payloads.positive?
        raise ArgumentError, "share must be a non-negative Numeric" unless share.is_a?(Numeric) && share >= 0
        raise ArgumentError, "min_interval must be non-negative seconds" unless
          min_interval.is_a?(Numeric) && min_interval >= 0

        super
      end

      # The backlog that is due, given what the last load read (+baseline+).
      def threshold(baseline) = [min_payloads, (share * baseline.to_i).ceil].max

      # Is a load due for +measure+ (LoadBacklog::Measure) at +now+?
      # +last_try+: when this run last tried one (nil = never).
      def due?(measure, now:, last_try: nil)
        return false unless measure&.positive? && measure.unloaded >= threshold(measure.baseline)

        since = [measure.last_load_at, last_try].compact.max
        since.nil? || now - since >= min_interval
      end
    end

    # const: the periodic load every Schedule declares unless it names its
    # own — 500 payloads or a quarter of what the last load read, whichever
    # is more, at most every six hours (LoadRule says why)
    DEFAULT_PERIODIC_LOAD = LoadRule.new(min_payloads: 500, share: 0.25, min_interval: 6 * 3600)

    # The declared cadence the phase slate reads off the adapter: how
    # often the lane runs, how many slices a phase spends, and how many
    # consecutive zero-yield slices stop a chained run. +suspended+ (a
    # reason string, nil = live) parks the lane by declaration: the
    # ratified posture of a source whose crawl waits on upstream (e.g.
    # "await upstream OCR serving") — `rail:plan` skips it, printing the
    # reason, and the boards' rail roster must mark it SUSPENDED.
    # +parked+ (a reason string, nil = live) parks the lane on the
    # operator's word rather than upstream's state (a cone decision
    # pending, a crawl stopped by ruling): the run roster shows it
    # "parked", no start applies, `rail:plan` skips it and the board
    # check counts no slices owed — until the declaration is lifted.
    #
    # +periodic_load+ (a LoadRule; nil = load at the crawl's end only): when
    # a RUNNING trickle (Ops::Trickle) pauses between slices to load what
    # it has fetched.
    Schedule = Data.define(:cadence, :slices_per_phase, :stop_after_zero_slices, :suspended, :parked,
                           :periodic_load) do
      def initialize(cadence:, slices_per_phase:, stop_after_zero_slices:, suspended: nil, parked: nil,
                     periodic_load: DEFAULT_PERIODIC_LOAD)
        { "suspended" => suspended, "parked" => parked }.each do |key, reason|
          next if reason.nil? || (reason.is_a?(String) && !reason.strip.empty?)

          raise ArgumentError, "#{key} names its reason (a non-empty String) or is nil"
        end

        super
      end

      def suspended? = !suspended.nil?
      def parked? = !parked.nil?
    end

    # Every Schedule +klass+ declares — a bare Schedule constant or a
    # Spec constant's — distinct, in constant order (the rail roster rule
    # Ops::RailPlan and the boards' suspension probe share).
    #
    # A constant still behind an autoload stub is skipped unread: a
    # declaration is never one, and touching a stub loads it (Ruby 3.3's
    # Object carries one for SortedSet that raises).
    def self.schedules_of(klass)
      klass.constants(false).filter_map do |name|
        next if klass.autoload?(name, false)

        case klass.const_get(name, false)
        in Schedule => schedule then schedule
        in Spec => spec then spec.schedule
        else nil
        end
      end.compact.uniq
    end

    # The suspension +klass+ declares — the reason of its first suspended
    # Schedule (schedules_of), nil when none. The ONE reader the run
    # roster's "suspended" state and the crawl start's refusal share, so
    # what the roster says and what a start does cannot drift apart.
    def self.suspension(klass) = schedules_of(klass).find(&:suspended?)&.suspended

    # The parking +klass+ declares on the operator's word — the reason of
    # its first parked Schedule, nil when none (the roster's "parked" state
    # and the crawl start's refusal share it, as they share #suspension).
    def self.parking(klass) = schedules_of(klass).find(&:parked?)&.parked

    # The optional crawl-list hook: an adapter whose list of ids (a book
    # index, an API census) only its fetch reads declares
    # ensure_crawl_census!(workdir, progress:) — fetch the list into
    # +workdir+ when it is not held (one shape with the adapters'
    # ensure_census!), returning a one-line note, or nil when it was held.
    # The trickle runner calls it before its first slice, so a crawl of a
    # never-synced source seeds its own list instead of finding an empty
    # cone.
    def self.seeds_census?(adapter) = adapter.respond_to?(:ensure_crawl_census!)

    # The hook bound to +workdir+ (nil when the adapter declares none).
    def self.census_seed(adapter, workdir, progress = nil)
      return nil unless seeds_census?(adapter)

      -> { adapter.ensure_crawl_census!(workdir, progress: progress) }
    end

    # Does a persisted report (Engine#last_slice, the JSON shape) record the
    # cone's end? The last slice found nothing to select, or left nothing
    # selectable — over a census that held something (a slice over an EMPTY
    # census found no cone at all: the list a never-synced source fetches
    # was never fetched) — and no release has reopened the cone since. The
    # one rule the run roster and the rail plan read.
    def self.cone_done?(last_slice)
      return false unless last_slice.is_a?(Hash)
      return false if last_slice["census"] == 0 # rubocop:disable Style/NumericPredicate
      return false if last_slice.key?("reopened")

      last_slice["classification"] == "cone_exhausted" || last_slice.dig("remaining", "after") == 0 # rubocop:disable Style/NumericPredicate
    end

    # The stop reason an upstream-refusing slice (a Report) gives every
    # multi-slice runner — the chain and the trickle say the same words.
    def self.refusing_reason(report)
      probe = report.reprobe
      evidence = [probe[:status], probe[:http_status] && "HTTP #{probe[:http_status]}"].compact.join(" ")
      "upstream refusing wholesale — the held-id re-probe of #{probe[:id]} was refused (#{evidence}); " \
        "#{report.handed_back} refusal(s) of the slice handed back, re-asked when the crawl resumes — restart " \
        "once upstream serves again"
    end

    # A lane's one-time RELEASE, declared on its Engine (releases:): the
    # ledgered ids of +ledger_class+ that +select+ (id -> truthy) picks are
    # handed back to the crawl — unledgered, so the next slice asks them in
    # cone order — once. The rule exists for a ledger written under a page
    # test that was wrong: +name+ is its marker in the ledger (the release
    # never runs again once recorded, so an id truly refused upstream is
    # ledgered again by the slice that re-asks it, and stays ledgered).
    # +note+ is the progress line printed when it releases anything, a
    # format string given %<count>d.
    Release = Data.define(:name, :ledger_class, :select, :note) do
      def initialize(name:, ledger_class:, select:, note:)
        raise ArgumentError, "a release names its marker (a non-empty String)" if name.to_s.strip.empty?
        raise ArgumentError, "a release's select answers #call(id)" unless select.respond_to?(:call)

        super(name: name.to_s, ledger_class: ledger_class.to_s, select: select, note: note.to_s)
      end
    end

    # The words both say about a declared suspension.
    def self.suspension_note(reason)
      "suspended by declaration: #{reason} — no start applies until the declaration is lifted"
    end

    # The words both say about a declared parking.
    def self.parked_note(reason)
      "parked by declaration (the operator's word): #{reason} — no slice is owed and no start applies " \
        "until the declaration is lifted"
    end

    # One crawl lane's knobs. +classes+ maps each terminal Outcome status
    # (:denied / :empty / :timeout) to its ledger class name; +subclasses+
    # optionally names further classes per status (an upstream with two
    # kinds of refusal — a 404 "no text" beside a 403 — keeps them apart:
    # the Outcome names its ledger_class, the default is the status's own).
    # +codec+ is the ledger's on-disk shape (FLAT_CODEC unless the lane
    # keeps a nested one). +outage_statuses+ arms the OUTAGE BREAKER: an
    # answer of one of those statuses is staged, committed only when a later
    # id answers otherwise (upstream alive — the failures were real), and
    # +outage_run+ consecutive staged answers abort the slice with the run
    # dropped unledgered (upstream is down; the run is re-asked next slice).
    # +unserved_from+ names a lane's own class from before THE UNSERVED
    # RULE (a "server-error" subclass ledgered for good): its ids read as
    # the engine's unserved record — asked again by the next engine's first
    # slice as ids recorded earlier — and the class reads empty from then.
    # +answer_seconds+ is the measured time upstream takes to answer one
    # item, beside the delay between requests (0 for a page that answers at
    # once): a lane whose items are slow batches declares it, so the price
    # of a read never sliced is items × (delay + answer) and the run card's
    # heartbeat outlasts one answer.
    Spec = Data.define(:name, :ledger_file, :classes, :subclasses, :delay, :slice,
                       :timeout_attempts, :timeout_backoff, :schedule, :codec,
                       :outage_statuses, :outage_run, :unserved_from, :answer_seconds) do
      def initialize(name:, ledger_file:, classes:, delay:, slice:, schedule:, subclasses: {},
                     timeout_attempts: 3, timeout_backoff: 5.0, codec: FLAT_CODEC,
                     outage_statuses: [], outage_run: nil, unserved_from: [], answer_seconds: 0.0)
        raise ArgumentError, "codec must answer #load and #dump" unless
          codec.respond_to?(:load) && codec.respond_to?(:dump)

        outage_statuses = Array(outage_statuses).uniq.freeze
        self.class.validate_outage!(outage_statuses, outage_run, classes)

        unknown = classes.keys - TERMINAL
        raise ArgumentError, "classes map only #{TERMINAL.inspect} (got #{unknown.inspect})" unless unknown.empty?
        raise ArgumentError, "classes must declare at least one ledger class" if classes.empty?

        declared = [*classes.values, *subclasses.values.flatten].map(&:to_s)
        raise ArgumentError, "#{UNSERVED.inspect} is the engine's own record, not a lane's ledger class" if
          declared.include?(UNSERVED)

        unserved_from = Array(unserved_from).map(&:to_s).freeze
        raise ArgumentError, "unserved_from names declared classes only (got #{unserved_from.inspect})" unless
          (unserved_from - declared).empty?

        orphans = subclasses.keys - classes.keys
        raise ArgumentError, "subclasses refine declared classes only (got #{orphans.inspect})" unless orphans.empty?
        raise ArgumentError, "slice must be a positive Integer" unless slice.is_a?(Integer) && slice.positive?
        unless timeout_attempts.is_a?(Integer) && timeout_attempts.positive?
          raise ArgumentError, "timeout_attempts must be a positive Integer"
        end
        raise ArgumentError, "answer_seconds must be non-negative seconds" unless
          answer_seconds.is_a?(Numeric) && answer_seconds >= 0

        super(name: name.to_s, ledger_file: ledger_file.to_s,
              classes: classes.transform_values(&:to_s).freeze,
              subclasses: subclasses.transform_values { |names| Array(names).map(&:to_s).freeze }.freeze,
              delay: Float(delay), slice: slice,
              timeout_attempts: timeout_attempts, timeout_backoff: Float(timeout_backoff), schedule: schedule,
              codec: codec, outage_statuses: outage_statuses, outage_run: outage_run, unserved_from: unserved_from,
              answer_seconds: Float(answer_seconds))
      end

      def self.validate_outage!(statuses, run, classes)
        undeclared = statuses - classes.keys
        raise ArgumentError, "outage_statuses name declared classes only (got #{undeclared.inspect})" unless
          undeclared.empty?

        if statuses.empty?
          raise ArgumentError, "outage_run needs outage_statuses" unless run.nil?
        elsif !(run.is_a?(Integer) && run.positive?)
          raise ArgumentError, "outage_statuses need a positive Integer outage_run"
        end
      end

      def outage?(status) = outage_statuses.include?(status)

      # The seconds one item costs a read never sliced: the delay before it
      # and the time its answer takes.
      def item_seconds = delay + answer_seconds

      # Every ledger class: each status's own, then its subclasses.
      def class_names = classes.flat_map { |status, klass| [klass, *subclasses.fetch(status, [])] }.uniq

      # The ledger classes an Outcome of +status+ may name.
      def classes_for(status) = [classes[status], *subclasses.fetch(status, [])].compact
    end

    # One answer from fetch_one. +ledger_class+ (terminal answers only)
    # names one of the Spec's subclasses for the status; nil ledgers the
    # status's own class. An :unserved answer is the engine's (UNSERVED).
    #
    # A :halt (Outcome.halt) is the CLEAN STOP: upstream said "no more for
    # now" (a 429, a quota floor read off a good answer's header). It is no
    # answer about the id — never ledgered, never refused, the id stays
    # selectable — and it ends the slice at once (no further id, no
    # re-probe, no look-ahead). Its +reason+ is required; its evidence is
    # kept verbatim (a quota header is not an HTTP status + body head).
    Outcome = Data.define(:status, :evidence, :ledger_class, :reason) do
      def self.from_body(status, http_status:, body:, ledger_class: nil)
        new(status: status, evidence: { http_status: http_status, body_head: PacedCrawl.body_head(body) },
            ledger_class: ledger_class)
      end

      def self.halt(reason:, evidence: {}) = new(status: :halt, evidence: evidence, reason: reason)

      def initialize(status:, evidence: {}, ledger_class: nil, reason: nil)
        raise ArgumentError, "Outcome status must be one of #{STATUSES.inspect} (got #{status.inspect})" unless
          STATUSES.include?(status)
        raise ArgumentError, "only a terminal Outcome names a ledger class" if
          ledger_class && !TERMINAL.include?(status)
        raise ArgumentError, "a halt Outcome needs a reason" if status == :halt && reason.to_s.strip.empty?
        raise ArgumentError, "only a halt Outcome carries a reason" if reason && status != :halt

        evidence = evidence.to_h
        evidence = if status == :halt
                     evidence.dup
                   else
                     { http_status: evidence[:http_status], body_head: evidence[:body_head] }
                   end
        super(status: status, evidence: evidence.freeze, ledger_class: ledger_class&.to_s, reason: reason&.to_s)
      end

      def ok? = status == :ok
      def halt? = status == :halt
      # Upstream could not serve this one id now (THE UNSERVED RULE): a
      # 5xx, a listed id not found, a 200 that is not the page (no text
      # block) — never a verdict, asked again at the next engine's slice.
      def unserved? = status == :unserved
      def http_status = evidence[:http_status]
      def body_head = evidence[:body_head]
    end

    # Shared text rendering for Report and Diagnosis.
    module Render
      include Nabu::DurationFormat

      def census_text(held_delta: nil, ledgered_delta: nil)
        held_now = held_count
        ledgered_now = ledgered_counts.values.sum
        sum = held_now + ledgered_now + remaining_count
        breakdown = ledgered_counts.map { |klass, count| "#{klass} #{count}" }.join(", ")
        strays_note = strays.positive? ? "; #{strays} ledgered id(s) outside the census" : ""
        unless sum == census
          return "RECONCILIATION MISMATCH: census #{census} ≠ held #{held_now} + ledgered #{ledgered_now} " \
                 "[#{breakdown}] + remaining #{remaining_count} = #{sum} " \
                 "(an id is held AND ledgered, or ledgered twice)#{strays_note}"
        end

        "census #{census} = held #{held_now}#{delta(held_delta)} + ledgered #{ledgered_now}" \
          "#{delta(ledgered_delta)} [#{breakdown}] + remaining #{remaining_count} — reconciles#{strays_note}"
      end

      def slices_to_end = (remaining_count / slice.to_f).ceil

      private

      def delta(value) = value.nil? ? "" : format(" (%+d)", value)
    end

    # The slice report: returned structured, rendered by #lines, persisted
    # (#to_json_h) into the ledger's last_slice section.
    Report = Data.define(:name, :at, :classification, :slice, :census, :held, :ledgered, :remaining,
                         :strays, :attempted, :ok, :refused, :stuck, :frontier, :statuses, :samples,
                         :reprobe, :lookahead, :requests, :elapsed, :halt, :outage, :handed_back,
                         :unserved) do
      include Render

      # +handed_back+: the refusals a whole-site block made this slice
      # write, taken back out of the ledger (Engine#slice!) — 0 when none.
      # +unserved+: the ids this slice recorded as not served
      # ([{id:, http_status:, body_head:, again:}], again = asked again
      # after an earlier read's record).
      def initialize(handed_back: 0, unserved: [], **rest) = super

      def zero_yield? = ok.zero?
      # The slice ended on a clean stop (Outcome.halt): halt is {id:,
      # reason:, evidence:}.
      def halted? = !halt.nil?
      # The outage breaker tripped (outage is {aborted:, count:, ids:,
      # statuses:, last:}; aborted false = a staged run the slice's end left
      # uncommitted).
      def outage_aborted? = outage&.fetch(:aborted) == true
      # Yield OR frontier movement — what a chained run asserts per slice.
      def progressed? = ok.positive? || frontier[:moved].positive?
      def reconciles? = held[:after] + ledgered.values.sum { |pair| pair[:after] } + remaining[:after] == census
      def held_count = held[:after]
      def remaining_count = remaining[:after]
      def ledgered_counts = ledgered.transform_values { |pair| pair[:after] }
      def pace = requests.zero? ? nil : elapsed / requests
      def breakout = lookahead.find { |probe| probe[:status] == :ok }

      def lines
        out = []
        out << halt_text if halted?
        out << outage_text if outage
        out << verdict_text if (zero_yield? || classification == :upstream_refusing) && !halted? && !outage_aborted?
        out << tally_text
        out << census_text(held_delta: held[:after] - held[:before],
                           ledgered_delta: ledgered.values.sum { |pair| pair[:after] - pair[:before] })
        out << frontier_text
        out << samples_text unless samples.empty?
        out << unserved_text unless unserved.empty?
        out << reprobe_text if reprobe
        out << lookahead_text unless lookahead.empty?
        out << pace_text
        out.map { |line| "#{name}: #{line}" }
      end

      def to_json_h = JSON.parse(JSON.generate(to_h))

      private

      def label = classification.to_s.tr("_", "-")

      def verdict_text
        case classification
        when :cone_exhausted
          "ZERO-YIELD SLICE [cone-exhausted]: nothing left to select — the crawl reached the end of its cone"
        when :upstream_refusing then refusing_text
        else
          "ZERO-YIELD SLICE [#{label}]: #{attempted}/#{attempted} asked refused (#{statuses_text}) — the " \
          "frontier advanced #{frontier[:moved]} position(s) through a refusal stripe; the ledger is this " \
          "slice's yield"
        end
      end

      # A held id refused too: the refusals were the block's, not the
      # pages' — the slice handed them back (Engine#hand_back!).
      def refusing_text
        back = "#{handed_back} refusal(s) handed back (unledgered — the next slice asks those pages again)"
        if zero_yield?
          "ZERO-YIELD SLICE [upstream-refusing]: #{attempted}/#{attempted} asked refused (#{statuses_text}) " \
            "AND the held-id re-probe was refused — upstream is refusing wholesale, not per id; #{back}; " \
            "stop the chain"
        else
          "UPSTREAM-REFUSING SLICE: +#{ok} ok, then the slice ended on a run of refusals AND the held-id " \
            "re-probe was refused — a block began part-way through the slice; #{back}; stop the chain"
        end
      end

      def halt_text
        detail = halt[:evidence].to_h.map { |key, value| "#{key} #{value}" }.join(", ")
        detail = " (#{detail})" unless detail.empty?
        "CLEAN STOP at #{halt[:id]}: #{halt[:reason]}#{detail} — upstream asked the crawl to stop; the id " \
          "stays selectable (never ledgered) and the next slice starts there"
      end

      def outage_text
        ids = outage[:ids]
        span = ids.size == 1 ? ids.first : "#{ids.first}…#{ids.last}"
        what = "#{outage[:count]}#{' consecutive' if outage[:aborted]} outage answer(s) " \
               "(#{outage[:statuses].join(', ')}) at #{span}"
        what = "#{outage[:why]}; #{what}" if outage[:why]
        last = "last: #{outage[:last][:id]} #{evidence_text(outage[:last])}"
        if outage[:aborted]
          "OUTAGE ABORT: #{what} — upstream looks down; the run was dropped unledgered and stays selectable " \
            "(the next slice re-asks it), everything ledgered before it stands; #{last}"
        else
          "OUTAGE STAGE: #{what} uncommitted when the slice ended — no later id confirmed upstream alive; " \
            "left unledgered, re-asked next slice; #{last}"
        end
      end

      def tally_text
        classes = refused.map { |klass, count| "#{klass} +#{count}" }.join(", ")
        stuck_list = stuck.empty? ? "" : " (#{stuck.join(', ')})"
        "slice +#{ok} ok of #{attempted}/#{slice} asked (#{classes}); #{stuck.size} stuck on timeout#{stuck_list}"
      end

      def frontier_text
        return "frontier: end of cone (nothing was selectable)" if frontier[:before].nil?

        after = frontier[:after] || "end of cone"
        "frontier #{frontier[:before]} → #{after} (advanced #{frontier[:moved]} of #{census} position(s))"
      end

      def statuses_text
        return "no answers" if statuses.empty?

        text = statuses.map { |status, count| "#{status.nil? ? 'no HTTP status' : "HTTP #{status}"} ×#{count}" }
        text << "uniform" if statuses.size == 1
        text.join(", ")
      end

      def evidence_text(entry)
        status = entry[:http_status] ? " HTTP #{entry[:http_status]}" : ""
        body = entry[:body_head].to_s.empty? ? "" : " \"#{entry[:body_head]}\""
        "#{entry[:status]}#{status}#{body}"
      end

      def samples_text
        "refusal samples: #{samples.map { |entry| "#{entry[:id]} #{evidence_text(entry)}" }.join('; ')}"
      end

      def unserved_text
        items = unserved.map do |entry|
          status = entry[:http_status] ? "HTTP #{entry[:http_status]}" : "unreadable"
          "#{entry[:id]} #{status}#{' (again)' if entry[:again]}"
        end
        "NOT SERVED upstream: #{items.join('; ')} — recorded with status and date, the read went on; " \
          "asked again at the next sync"
      end

      def reprobe_text
        verdict = if reprobe[:status] == :ok
                    "upstream alive (the refusals are per id, not a block)"
                  else
                    "upstream refuses a known-good id (a wholesale block)"
                  end
        "re-probe of held #{reprobe[:id]}: #{evidence_text(reprobe.merge(body_head: nil))} — #{verdict}"
      end

      def lookahead_text
        probes = lookahead.map do |probe|
          "+#{probe[:ahead]} #{probe[:id]} #{evidence_text(probe.merge(body_head: nil))}"
        end
        found = breakout
        tail = if found
                 cost = pace ? ", ~#{format_duration(found[:ahead] * pace)} at the current pace" : ""
                 "servable text answers #{found[:ahead]} id(s) past the frontier " \
                   "(~#{(found[:ahead] / slice.to_f).ceil} slice(s)#{cost})"
               else
                 "no servable text within #{lookahead.map { |probe| probe[:ahead] }.max} id(s) probed"
               end
        "look-ahead: #{probes.join('; ')} — #{tail}"
      end

      def pace_text
        rate = pace ? " (#{format('%.2f', pace)} s/request)" : ""
        "#{requests} request(s) in #{format_duration(elapsed)}#{rate}; ~#{slices_to_end} slice(s) of #{slice} " \
          "to the end of the cone"
      end
    end

    # The offline view (Engine#diagnose): on-disk set arithmetic only —
    # no request is made.
    Diagnosis = Data.define(:name, :slice, :census, :held_count, :ledgered_counts, :remaining_count,
                            :strays, :frontier, :frontier_position, :last_slice) do
      include Render

      def reconciles? = held_count + ledgered_counts.values.sum + remaining_count == census

      def lines
        out = [census_text]
        out << if frontier
                 "frontier #{frontier} (position #{frontier_position} of #{census})"
               else
                 "frontier: end of cone (nothing selectable)"
               end
        out << last_slice_text
        out << "~#{slices_to_end} slice(s) of #{slice} to the end of the cone"
        out.map { |line| "#{name}: #{line}" }
      end

      private

      def last_slice_text
        return "last slice: none recorded" unless last_slice

        "last slice #{last_slice['at']}: #{last_slice['classification'].to_s.tr('_', '-')}, " \
          "+#{last_slice['ok']} ok of #{last_slice['attempted']} asked, #{last_slice['requests']} request(s)"
      end
    end

    # One pass over the universe: who is held, ledgered, selectable.
    Census = Data.define(:universe, :positions, :held, :ledgered, :selectable, :strays) do
      def total = universe.size
      def frontier = selectable.first
      def position(id) = id.nil? ? total : positions.fetch(id)
    end

    # The crawl engine for one lane over one working directory.
    class Engine
      attr_reader :spec, :dir

      MONOTONIC = -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }
      SLEEP = ->(seconds) { sleep(seconds) }
      NOW = -> { Time.now.utc }

      # +releases+: the lane's declared one-time Releases, applied in order
      # at the start of every slice! until each is recorded.
      def initialize(spec:, dir:, universe:, held:, fetch_one:, progress: nil,
                     clock: MONOTONIC, sleeper: SLEEP, now: NOW, releases: [])
        @spec = spec
        @releases = Array(releases).each { |rule| known_class!(rule.ledger_class) }.freeze
        @dir = dir
        @universe = universe
        @held = held
        @fetch_one = fetch_one
        @progress = progress
        @clock = clock
        @sleeper = sleeper
        @now = now
        @requests = 0
        @ledger = nil
        @reasked = nil # the ids this engine's first slice asked again (THE UNSERVED RULE)
        @reasked_meta = {}
      end

      # The ids recorded as not served, {id => {"http_status", "at",
      # "since", "note"}} in id order, as on disk.
      def unserved
        load_ledger! if @ledger.nil?
        @unserved.sort.to_h
      end

      # Whether the universe names no id at all (no list held), read
      # offline — no held? scan.
      def universe_empty? = @universe.call.empty?

      # The ids a slice would select now (universe − held − ledgered, in
      # census order), read offline — no request.
      def selectable
        load_ledger!
        scan.selectable
      end

      # ONE id asked through the lane's fetch_one at its pace, retried as a
      # slice retries (timeouts; an unservable answer once more), recorded
      # nowhere (no ledger, no report): the wider sample before a long read
      # (PacedCrawl::Sample). An :ok answer stored its payload as any slice
      # would.
      def ask_one(id) = fetch_with_retries(id.to_s)

      # Every request this engine has made (slices and probes alike).
      attr_reader :requests
      # The lane's declared one-time Releases.
      attr_reader :releases

      # A copy of this engine with +held+ and/or +fetch_one+ wrapped: each
      # override is called as (id, original) — the conformance suite's
      # bookkeeping-bug injection (a lying held? oracle, an :ok that stores
      # nothing) against a lane's real wiring. +universe+ (a lambda) and
      # +spec+ replace the lane's own (the unserved law's id list and slice
      # over a lane's real fetch).
      def rewire(held: nil, fetch_one: nil, universe: nil, spec: nil)
        original_held = @held
        original_fetch = @fetch_one
        self.class.new(
          spec: spec || self.spec, dir: dir, universe: universe || @universe, progress: @progress,
          clock: @clock, sleeper: @sleeper, now: @now, releases: @releases,
          held: held ? ->(id) { held.call(id, original_held) } : original_held,
          fetch_one: fetch_one ? ->(id) { fetch_one.call(id, original_fetch) } : original_fetch
        )
      end

      def ledger_path = File.join(dir, spec.ledger_file)

      # {class name => sorted ids}, as on disk.
      def ledger
        load_ledger! if @ledger.nil?
        spec.class_names.to_h { |klass| [klass, @ledger[klass].to_a.sort] }
      end

      # The last persisted report (JSON shape), or nil.
      def last_slice
        load_ledger! if @ledger.nil?
        @last_slice
      end

      # Hand the ids of +class_name+ the block selects back to the crawl:
      # removed from the class (the block sees its ids, sorted), the ledger
      # written atomically, the released ids returned (sorted). With
      # +marker+, the release runs once: a marker already recorded selects
      # nothing, and a run records it (with its count, even zero). A release
      # outdates a persisted last slice in place — "reopened" names it and
      # the held / ledgered / remaining counts are re-read — so a cone the
      # last slice recorded exhausted reads open (PacedCrawl.cone_done?).
      def release!(class_name, marker: nil, &select)
        known_class!(class_name)
        load_ledger!
        return [] if marker && released?(marker)

        ids = @ledger[class_name].to_a.sort.select(&select)
        @ledger[class_name].subtract(ids)
        @released[marker.to_s] = { "at" => @now.call.iso8601, "class" => class_name, "released" => ids.size } if marker
        reopen!(class_name, marker, ids.size) if !ids.empty? && @last_slice
        write_ledger! if marker || !ids.empty?
        ids
      end

      # Has the release named +marker+ run on this ledger?
      def released?(marker)
        load_ledger! if @ledger.nil?
        @released.key?(marker.to_s)
      end

      # The declared releases not yet recorded, {marker => the ids each
      # would release now} — read off the ledger alone (no universe, no
      # held?), nothing written.
      def pending_releases
        return {} if @releases.empty?

        load_ledger!
        @releases.reject { |rule| released?(rule.name) }.to_h do |rule|
          [rule.name, @ledger[rule.ledger_class].to_a.sort.select { |id| rule.select.call(id) }]
        end
      end

      # The ledgered ids at census positions from +from+ (inclusive) up to
      # +to+ (exclusive; nil = the cone's end), {class name => ids in cone
      # order}, empty classes left out — read off the universe and the
      # ledger alone (no held?, no request), nothing written. nil when a
      # frontier id is not in the census. The span a past slice's frontier
      # crossed (Ops::BlockReview).
      def ledgered_span(from, to)
        load_ledger!
        universe = Array(@universe.call).map(&:to_s).uniq
        first = universe.index(from.to_s)
        last = to.nil? ? universe.size : universe.index(to.to_s)
        return nil if first.nil? || last.nil?

        universe[first...last].each_with_object({}) do |id, span|
          klass = all_classes.find { |name| @ledger[name].include?(id) } or next
          (span[klass] ||= []) << id
        end
      end

      # Run one slice; returns its Report (also persisted into the ledger).
      # The declared releases still pending run first.
      def slice!
        load_ledger!
        apply_releases!
        reask_unserved! if @reasked.nil?
        started = @clock.call
        requests_before = @requests
        before = scan
        tally = run_slice(before)
        after = scan
        guard_frontier!(tally[:asked] - tally.dig(:outage, :ids).to_a, after)
        reprobe = reprobe?(tally) ? reprobe!(before, tally) : nil
        classification = classify(tally, reprobe)
        handed_back = classification == :upstream_refusing ? hand_back!(tally) : 0
        after = scan if handed_back.positive?
        lookahead = classification == :all_refused ? lookahead!(after, tally) : []
        classification = :clean_stop if tally[:halt]
        after = scan if lookahead.any? { |probe| probe[:status] == :ok }
        report = build_report(before: before, after: after, tally: tally, reprobe: reprobe,
                              lookahead: lookahead, classification: classification, handed_back: handed_back,
                              requests: @requests - requests_before, elapsed: @clock.call - started)
        @last_slice = report.to_json_h
        write_ledger!
        report
      end

      # The offline diagnosis: universe + held? + the on-disk ledger, no
      # fetch_one call.
      def diagnose
        load_ledger!
        census = scan
        Diagnosis.new(
          name: spec.name, slice: spec.slice, census: census.total, held_count: census.held.size,
          ledgered_counts: census.ledgered, remaining_count: census.selectable.size, strays: census.strays,
          frontier: census.frontier, frontier_position: census.frontier && census.position(census.frontier),
          last_slice: @last_slice
        )
      end

      private

      def known_class!(class_name)
        return if spec.class_names.include?(class_name.to_s)

        raise ArgumentError, "#{spec.name}: no ledger class #{class_name.to_s.inspect} " \
                             "(declared: #{spec.class_names.join(', ')})"
      end

      def apply_releases!
        @releases.each do |rule|
          ids = release!(rule.ledger_class, marker: rule.name) { |id| rule.select.call(id) }
          say("#{spec.name}: #{format(rule.note, count: ids.size)} (release #{rule.name})") unless ids.empty?
        end
      end

      # The persisted report after a release: its counts re-read, the
      # release named.
      def reopen!(class_name, marker, count)
        census = scan
        slice = @last_slice.merge(
          "reopened" => { "at" => @now.call.iso8601, "release" => marker&.to_s, "class" => class_name,
                          "released" => count }.compact,
          "held" => @last_slice.fetch("held", {}).merge("after" => census.held.size),
          "remaining" => @last_slice.fetch("remaining", {}).merge("after" => census.selectable.size)
        )
        ledgered = slice.fetch("ledgered", {})
        slice["ledgered"] = ledgered.to_h do |klass, pair|
          fresh = pair.is_a?(Hash) && census.ledgered.key?(klass)
          [klass, fresh ? pair.merge("after" => census.ledgered[klass]) : pair]
        end
        @last_slice = slice
      end

      # The engine-owned record beside the lane's classes.
      def all_classes = [*spec.class_names, UNSERVED]

      # THE UNSERVED RULE's ask again: the first slice of every engine
      # hands each recorded id back to selection (in memory; the slice
      # writes), its record kept aside so a second failure keeps the date
      # it was first recorded and counts toward no breaker.
      def reask_unserved!
        @reasked = @unserved.keys.to_set
        @reasked_meta = @unserved.dup
        return if @reasked.empty?

        @unserved.clear
        @ledger[UNSERVED].clear
        sample = @reasked.first(3).join(", ")
        say("#{spec.name}: #{@reasked.size} id(s) not served at an earlier read asked again " \
            "(#{sample}#{'…' if @reasked.size > 3})")
      end

      def run_slice(census)
        tally = { asked: [], ok: 0, refused: spec.class_names.to_h { |klass| [klass, 0] },
                  stuck: [], refusals: [], halt: nil, staged: [], outage: nil, trail: [], unserved: [],
                  fresh_unserved: 0 }
        census.selectable.each do |id|
          break if tally[:asked].size >= spec.slice
          next if @held.call(id) # held since the scan: never re-fetched

          outcome = fetch_with_retries(id)
          break note_halt!(tally, id, outcome) if outcome.halt?

          if outcome.unserved?
            stage_unserved!(tally, id, outcome)
            break if tally[:outage]
          elsif spec.outage?(outcome.status)
            stage!(tally, id, outcome)
            break if tally[:outage]
          else
            commit_staged!(tally)
            record!(tally, id, outcome)
          end
          report_progress(tally)
        end
        note_uncommitted!(tally)
        if tally[:asked].empty? && !tally[:halt] && !census.selectable.empty?
          raise SelectionEmptyError,
                "#{spec.name}: selection offered nothing while #{census.selectable.size} id(s) remain " \
                "(first: #{census.frontier}) — the held? oracle disagrees with itself"
        end
        tally
      end

      # A clean stop: noted on the tally (the id is NOT asked — it got no
      # answer about itself), never ledgered.
      def note_halt!(tally, id, outcome)
        tally[:halt] = { id: id, reason: outcome.reason, evidence: outcome.evidence }
        say("#{spec.name}: clean stop at #{id} — #{outcome.reason}")
      end

      def record!(tally, id, outcome)
        tally[:asked] << id
        if outcome.ok?
          tally[:ok] += 1
          tally[:trail].clear # the slice's trailing run of refusals restarts after every answer
          return
        end

        ledger!(tally, id, outcome)
        write_ledger! # a killed slice resumes with what it learned
      end

      # The ledger class +outcome+ lands in, or a raise when the lane
      # declares none for it.
      def ledger_class!(id, outcome)
        klass = outcome.ledger_class || spec.classes[outcome.status]
        return klass if klass && spec.classes_for(outcome.status).include?(klass)

        raise Error, "#{spec.name}: fetch_one answered #{outcome.status}#{" (#{klass})" if klass} for #{id}, " \
                     "which this lane declares no such ledger class for"
      end

      # In memory only — the caller writes.
      def ledger!(tally, id, outcome)
        klass = ledger_class!(id, outcome)
        @ledger[klass] << id
        tally[:trail] << [id, klass]
        tally[:refused][klass] += 1
        tally[:stuck] << id if outcome.status == :timeout
        tally[:refusals] << [id, outcome]
      end

      # The outage breaker: an outage-status answer waits off the ledger
      # (it spent its budget unit); outage_run of them in a row abort.
      def stage!(tally, id, outcome)
        ledger_class!(id, outcome)
        tally[:asked] << id
        tally[:staged] << [id, outcome]
        return if tally[:staged].count { |_id, staged| !staged.unserved? } < spec.outage_run

        tally[:outage] = outage_entry(tally[:staged], aborted: true)
        say("#{spec.name}: #{tally[:staged].size} consecutive outage answer(s) — upstream looks down; " \
            "slice aborted, the run left unledgered")
      end

      # THE UNSERVED RULE: an id asked again after an earlier record is
      # recorded at once (it says nothing of upstream now); a fresh one is
      # staged like an outage answer — committed when a later id answers,
      # or at the slice's end — and UNSERVED_RUN staged in a row, or more
      # than UNSERVED_MAX fresh in the slice, abort it with the staged run
      # dropped unrecorded.
      def stage_unserved!(tally, id, outcome)
        tally[:asked] << id
        if @reasked.include?(id)
          record_unserved!(tally, id, outcome)
          return write_ledger!
        end

        tally[:staged] << [id, outcome]
        tally[:fresh_unserved] += 1
        run = tally[:staged].count { |_id, staged| staged.unserved? }
        if run >= UNSERVED_RUN
          why = "#{run} unservable id(s) in a row"
        elsif tally[:fresh_unserved] > UNSERVED_MAX
          why = "#{tally[:fresh_unserved]} unservable id(s) in one slice (more than #{UNSERVED_MAX}) — the site " \
                "or the fetcher is at fault, not the items"
        else
          return
        end
        tally[:outage] = outage_entry(tally[:staged], aborted: true).merge(why: why)
        say("#{spec.name}: #{why} — slice aborted, the run left unrecorded")
      end

      # Into the engine's own record (in memory; the caller writes): the
      # status and date of this answer, the date first recorded kept.
      def record_unserved!(tally, id, outcome)
        at = @now.call.iso8601
        since = @reasked_meta.dig(id, "since") || @reasked_meta.dig(id, "at") || at
        @unserved[id] = { "http_status" => outcome.http_status, "at" => at, "since" => since,
                          "note" => outcome.body_head }.compact
        @ledger[UNSERVED] << id
        tally[:refused][UNSERVED] = tally[:refused].fetch(UNSERVED, 0) + 1
        tally[:trail] << [id, UNSERVED]
        tally[:refusals] << [id, outcome]
        tally[:unserved] << evidence(id, outcome).slice(:id, :http_status, :body_head)
                                                 .merge(again: @reasked.include?(id))
        say("#{spec.name}: #{id} not served (#{outcome.http_status ? "HTTP #{outcome.http_status}" : 'unreadable'}) " \
            "— recorded, the read goes on")
      end

      # A later id answered: upstream is alive, the staged failures were
      # real — they commit, in one write.
      def commit_staged!(tally)
        return if tally[:staged].empty?

        tally[:staged].each do |id, outcome|
          outcome.unserved? ? record_unserved!(tally, id, outcome) : ledger!(tally, id, outcome)
        end
        tally[:staged].clear
        write_ledger!
      end

      # At the slice's end the staged unservable ids are recorded (a record
      # is asked again at the next engine anyway); staged outage answers no
      # later id confirmed stay unledgered (re-asked next slice), and the
      # report names them.
      def note_uncommitted!(tally)
        return if tally[:outage] || tally[:staged].empty?

        unserved, staged = tally[:staged].partition { |_id, outcome| outcome.unserved? }
        unserved.each { |id, outcome| record_unserved!(tally, id, outcome) }
        write_ledger! unless unserved.empty?
        tally[:staged] = staged
        tally[:outage] = outage_entry(staged, aborted: false) unless staged.empty?
      end

      def outage_entry(staged, aborted:)
        id, outcome = staged.last
        { aborted: aborted, count: staged.size, ids: staged.map(&:first),
          statuses: staged.map { |_id, staged_outcome| staged_outcome.status }.uniq,
          last: evidence(id, outcome) }
      end

      def report_progress(tally)
        return unless (tally[:asked].size % PROGRESS_EVERY).zero?

        refused = tally[:refused].values.sum
        say("#{spec.name}: +#{tally[:ok]} ok, #{refused} refused (#{tally[:asked].size}/#{spec.slice})…")
      end

      def say(line) = @progress&.call("#{line}\n")

      def request(id)
        @sleeper.call(spec.delay) if spec.delay.positive? && @requests.positive?
        @requests += 1
        outcome = ask(id)
        raise Error, "#{spec.name}: fetch_one must answer a PacedCrawl::Outcome (got #{outcome.class})" unless
          outcome.is_a?(Outcome)

        outcome
      end

      # fetch_one, with what it raises read by THE UNSERVED RULE: a body
      # that would not parse, or an HTTP status of UNSERVED_HTTP, is this
      # one id not served; anything else goes on up and stops the read.
      def ask(id)
        @fetch_one.call(id)
      rescue Nabu::ParseError => e
        Outcome.new(status: :unserved, evidence: { body_head: PacedCrawl.body_head(e.message) })
      rescue Nabu::FetchError => e
        status = PacedCrawl.unservable_status(e) or raise
        Outcome.new(status: :unserved, evidence: { http_status: status, body_head: PacedCrawl.body_head(e.message) })
      end

      # An unservable answer is asked once more (after the lane's delay);
      # the second answer stands, whatever it is.
      def fetch_with_retries(id)
        outcome = fetch_with_timeouts(id)
        return outcome unless outcome.unserved?

        say("#{spec.name}: #{id} not served (#{outcome.http_status || 'unreadable'}), asking once more…")
        fetch_with_timeouts(id)
      end

      # A timeout is retried with doubling backoff; only timeout_attempts
      # consecutive timeouts give up (the caller ledgers the timeout class).
      def fetch_with_timeouts(id)
        attempts = spec.timeout_attempts
        outcome = nil
        attempts.times do |attempt|
          outcome = request(id)
          return outcome unless outcome.status == :timeout
          break if attempt == attempts - 1

          say("#{spec.name}: #{id} timed out (attempt #{attempt + 1}/#{attempts}), retrying…")
          backoff = spec.timeout_backoff * (2**attempt)
          @sleeper.call(backoff) if backoff.positive?
        end
        say("#{spec.name}: #{id} timed out #{attempts}× — ledgered #{spec.classes[:timeout]}, moving on")
        outcome
      end

      def guard_frontier!(asked, after)
        selectable = after.selectable.to_set
        frozen = asked.select { |id| selectable.include?(id) }
        return if frozen.empty?

        raise FrozenFrontierError,
              "#{spec.name}: frontier frozen — #{frozen.size} asked id(s) still selectable after the slice " \
              "(first: #{frozen.first}); held?/the ledger are not recording outcomes"
      end

      # A refused re-probe is a block whatever the slice yielded before it
      # began (the re-probe only runs when the slice ENDED on refusals).
      def classify(tally, reprobe)
        return :clean_stop if tally[:halt]
        return :outage_abort if tally.dig(:outage, :aborted)
        return :upstream_refusing if reprobe && reprobe[:status] != :ok
        return :yield if tally[:ok].positive?
        return :cone_exhausted if tally[:asked].empty?

        :all_refused
      end

      # The held-id re-probe runs when the slice asked something, ended on
      # its own (no clean stop, no outage abort) and nothing answered at
      # all — or it ended on a run of refusals after answers: a block that
      # began part-way through.
      def reprobe?(tally)
        return false if tally[:asked].empty? || tally[:halt] || tally.dig(:outage, :aborted)

        tally[:ok].zero? || !tally[:trail].empty?
      end

      # THE BLOCK RULE: the refusals a whole-site block made the slice
      # write — its trailing run of refusals, the whole slice when nothing
      # answered — are taken back out of the ledger in one write, so the
      # next slice asks those pages again. Returns how many.
      def hand_back!(tally)
        trail = tally[:trail]
        return 0 if trail.empty?

        trail.each do |id, klass|
          @ledger[klass].delete(id)
          @unserved.delete(id) if klass == UNSERVED
        end
        write_ledger!
        say("#{spec.name}: upstream refuses a held id — #{trail.size} refusal(s) of this slice handed back " \
            "(#{trail.first.first}…#{trail.last.first}), re-asked next slice")
        trail.size
      end

      # ONE request on a held id — the nearest before the slice's frontier —
      # answers upstream-alive vs wholesale-block. nil when nothing is held.
      # A halt answered to the re-probe is the clean stop, not a block.
      def reprobe!(census, tally)
        limit = census.position(census.frontier)
        target = census.held.reverse_each.find { |id| census.positions[id] < limit } || census.held.first
        return nil unless target

        outcome = request(target)
        return evidence(target, outcome) unless outcome.halt?

        note_halt!(tally, target, outcome)
        nil
      end

      # Up to LOOKAHEAD_PROBES probes at slice × 2^k ids past the new
      # frontier (clamped to the remaining cone): where does servable text
      # resume?
      # (A halted probe ends the probing: the clean stop.)
      def lookahead!(census, tally)
        pool = census.selectable
        return [] if pool.empty?

        aheads = (0...LOOKAHEAD_PROBES).map { |k| [spec.slice * (2**k), pool.size].min }.uniq
        probes = []
        aheads.each do |ahead|
          id = pool[ahead - 1]
          outcome = request(id)
          break note_halt!(tally, id, outcome) if outcome.halt?

          probes << evidence(id, outcome).merge(ahead: ahead)
        end
        probes
      end

      def evidence(id, outcome)
        { id: id, status: outcome.status, http_status: outcome.http_status, body_head: outcome.body_head }
      end

      def build_report(before:, after:, tally:, reprobe:, lookahead:, classification:, handed_back:, requests:,
                       elapsed:)
        refusals = tally[:refusals]
        statuses = refusals.map { |_id, outcome| outcome.http_status }.tally
        ledgered = (before.ledgered.keys | after.ledgered.keys).to_h do |klass|
          [klass, { before: before.ledgered.fetch(klass, 0), after: after.ledgered.fetch(klass, 0) }]
        end
        Report.new(
          name: spec.name, at: @now.call.iso8601, classification: classification, slice: spec.slice,
          census: after.total,
          held: { before: before.held.size, after: after.held.size },
          ledgered: ledgered,
          remaining: { before: before.selectable.size, after: after.selectable.size },
          strays: after.strays, attempted: tally[:asked].size, ok: tally[:ok], refused: tally[:refused],
          stuck: tally[:stuck], frontier: frontier(before, after), statuses: statuses,
          samples: refusals.first(REFUSAL_SAMPLES).map { |id, outcome| evidence(id, outcome) },
          reprobe: reprobe, lookahead: lookahead, requests: requests, elapsed: elapsed.to_f, halt: tally[:halt],
          outage: tally[:outage], handed_back: handed_back,
          # (a record a block handed back is not one)
          unserved: tally[:unserved].select { |entry| @unserved.key?(entry[:id]) }
        )
      end

      def frontier(before, after)
        from = before.frontier
        to = after.frontier
        moved = from.nil? ? 0 : [after.position(to) - before.position(from), 0].max
        { before: from, before_position: from && before.position(from), after: to,
          after_position: to && after.position(to), moved: moved }
      end

      def scan
        universe = Array(@universe.call).map(&:to_s).uniq
        positions = universe.each_with_index.to_h
        names = @ledger[UNSERVED].empty? ? spec.class_names : all_classes
        ledgered = names.to_h { |klass| [klass, 0] }
        held = []
        selectable = []
        universe.each do |id|
          classes = names.select { |klass| @ledger[klass].include?(id) }
          classes.each { |klass| ledgered[klass] += 1 }
          if @held.call(id)
            held << id
          elsif classes.empty?
            selectable << id
          end
        end
        strays = names.reduce(Set.new) { |all, klass| all | @ledger[klass] }.count { |id| !positions.key?(id) }
        Census.new(universe: universe, positions: positions, held: held, ledgered: ledgered,
                   selectable: selectable, strays: strays)
      end

      # Every read and write goes through spec.codec; the engine owns the
      # top-level last_slice beside whatever the codec writes. A ledger from
      # before a class existed reads that class empty; an unreadable ledger
      # reads blank (the mold's posture — it is rebuilt by re-asking, never
      # by guessing).
      def load_ledger!
        data = begin
          File.file?(ledger_path) ? JSON.parse(File.read(ledger_path)) : {}
        rescue JSON::ParserError
          {}
        end
        data = {} unless data.is_a?(Hash)
        @last_slice = data[LAST_SLICE]
        @released = data[RELEASED].is_a?(Hash) ? data[RELEASED].dup : {}
        @unserved = load_unserved(data[UNSERVED])
        @raw = data.except(LAST_SLICE, RELEASED, UNSERVED)
        loaded = spec.codec.load(@raw)
        @ledger = spec.class_names.to_h { |klass| [klass, loaded.fetch(klass, Set.new).to_set] }
        spec.unserved_from.each do |klass|
          @ledger[klass].each { |id| @unserved[id] ||= { "note" => "recorded by the lane's #{klass} class" } }
          @ledger[klass].clear
        end
        @ledger[UNSERVED] = @unserved.keys.to_set
      end

      def load_unserved(section)
        return {} unless section.is_a?(Hash)

        section.to_h { |id, meta| [id.to_s, meta.is_a?(Hash) ? meta : {}] }
      end

      def write_ledger!
        FileUtils.mkdir_p(dir)
        doc = spec.codec.dump(spec.class_names.to_h { |klass| [klass, @ledger[klass].dup] }, @raw)
        @raw = doc.except(LAST_SLICE, RELEASED, UNSERVED)
        doc = @raw.dup
        doc[RELEASED] = @released unless @released.empty?
        doc[UNSERVED] = @unserved.sort.to_h unless @unserved.empty?
        doc[LAST_SLICE] = @last_slice if @last_slice
        File.write("#{ledger_path}.tmp", JSON.pretty_generate(doc))
        File.rename("#{ledger_path}.tmp", ledger_path)
      end
    end
  end
end
