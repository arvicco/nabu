# frozen_string_literal: true

require "date"
require "time"

require_relative "../errors"
require_relative "../eta"
require_relative "../paced_crawl"
require_relative "../store/stage_timings"
require_relative "load_cost"

module Nabu
  module Ops
    # THE PRICE OF A LONG RUN, AND THE ASK RULE (architecture §20 "Run
    # requests" — when the loop asks). The tool, not the loop, decides
    # whether a loop start runs without asking or files a request: it
    # prices the job from the library's own timing records, then asks
    # when the price passes the owner's half-hour line (ASK_LINE) and the
    # job does not fit the phase's allowance for longer jobs (PHASE_BUDGET:
    # one hour of price a phase, counted from the gate mark — the jobs
    # over the line the loop started unasked since it, with this one, at
    # most the allowance; a job priced over the allowance always asks).
    # Nothing
    # here is a guess typed by a caller: a builder's "about two hours" is
    # not a price.
    #
    # The parts:
    #
    #   RateTable  per-passage rates computed live from the stage-timings
    #              ledger (the syncs of the last RATE_WINDOW days that
    #              indexed RATE_MIN_ROWS passages or more): the write
    #              allowance (load_p50), the unmeasured parse (load_p90),
    #              the index (index_p75) and the planner pass (analyze_p75)
    #   Measure    a read-only measurement of a fetched source: discover
    #              for the document count, then a parse sample spread
    #              over the documents, time-boxed at SAMPLE_SECONDS —
    #              nothing written anywhere
    #   price      per kind: a re-load (the scope's last sync stages, the
    #              load scaled by documents, the index from a ROW-COUNTED
    #              index write — never a row-less slice timing of an older
    #              write grain), a first load (parse + write + index +
    #              analyze from the measurement and the rates), a crawl
    #              (remaining × the per-item pace of its last slice, else
    #              its declared delay), a command kind (the ledger; else
    #              the slowest recorded rate of the kind; else no price,
    #              and it always asks)
    #   decide     ask or not, with the words the card carries
    #   limit_for  the limit a run is stopped at: max(LIMIT_FACTOR × the
    #              estimate, LIMIT_FLOOR), rounded up to LIMIT_STEP; a
    #              caller may lower it, never raise it (cap!)
    #   tally      the seconds of over-the-line jobs the loop started
    #              without asking since the last gate mark
    #
    # Under ops/, outside the derivation fingerprint: it reads the ledger,
    # the run cards and the fetched tree, and writes nothing.
    module RunPricing
      # const: a job priced over this asks (the owner's half-hour line)
      ASK_LINE = 30 * 60
      # const: seconds of price a phase of over-the-line jobs the loop may start unasked (ruled 2026-12-24)
      PHASE_BUDGET = 3600
      # const: the limit is this multiple of the estimate
      LIMIT_FACTOR = 3
      # const: no limit below this
      LIMIT_FLOOR = 15 * 60
      # const: the limit is rounded up to a multiple of this
      LIMIT_STEP = 15 * 60
      # const: days of the stage-timings ledger the rate table reads
      RATE_WINDOW = 30
      # const: a sync counts for the rate table only from this many indexed passages
      RATE_MIN_ROWS = 100_000
      # const: fewer syncs than this in the window and the rate table reads the whole ledger
      RATE_MIN_SYNCS = 5
      # const: the parse sample's time box, seconds
      SAMPLE_SECONDS = 60
      # const: the contiguous runs the parse sample is spread over
      SAMPLE_SEGMENTS = 4
      # const: written on every priced card (priced.rule_version)
      RULE_VERSION = 1
      # const: seconds before an fts_append row its sync's load row may lie
      JOIN_WINDOW = 3 * 3600
      # const: seconds between a slice timing and the row-counted write unit timed inside it
      UNIT_BESIDE = 120

      # The index stages of a sync: priced together as the index step,
      # never summed from their own rows (a slice timing is the unit's
      # container; a shadow is priced only by a forecast).
      INDEX_STAGES = %w[index_slice fts_append fts_rewrite fts_shadow fts_relief].freeze
      # The index write units that record the rows they wrote.
      UNIT_STAGES = %w[fts_append fts_rewrite].freeze
      # The stages a re-load's price does not take from the last sync.
      NOT_SUMMED = (%w[fetch load analyze] + INDEX_STAGES).freeze

      # A run's price: +seconds+ nil = no price (said in +note+, the
      # basis); +whole_index+: the price includes a whole-index shadow
      # rebuild; +changes+: what the run changes (documents, passages,
      # disk bytes, a note), nil when not measured.
      Price = Data.define(:seconds, :note, :whole_index, :changes) do
        def initialize(seconds:, note:, whole_index: false, changes: nil) = super
        def priced? = !seconds.nil?
        def render = priced? ? "~#{Nabu::Eta.format_seconds(seconds)} (#{note})" : note
      end

      # The price could not be taken as asked: the line says what to give.
      class Unpriced < Nabu::Error; end

      # The ask rule's verdict for one price: +ask+, and the words a card
      # carries as why_asked (or why not).
      Decision = Data.define(:ask, :price, :tally, :budget, :why)

      module_function

      def ms(rate) = format("%.3f ms", rate * 1000.0)

      def span(seconds) = Nabu::Eta.format_seconds(seconds)

      def commas(count) = Nabu::Eta.commas(count.round)

      # The linear-interpolated +fraction+ percentile of +values+.
      def percentile(values, fraction)
        sorted = values.sort
        return nil if sorted.empty?

        index = fraction * (sorted.size - 1)
        low = sorted[index.floor]
        high = sorted[index.ceil]
        low + ((high - low) * (index - index.floor))
      end

      # -- the rate table ------------------------------------------------------------

      # Rates in seconds per passage (+analyze_p75+ in seconds), from
      # +syncs+ syncs of +from+..+to+; +whole_ledger+ when the window held
      # too few and every sync on record was read. Empty (every rate nil)
      # on a ledger with none.
      RateTable = Data.define(:load_p50, :load_p75, :load_p90, :load_max, :index_p75, :analyze_p75, :syncs,
                              :analyzes, :today, :whole_ledger) do
        def empty? = load_p50.nil?

        # The worst load rate against the usual (p75) one (shown by
        # `runs price --rates`; the limit's fixed factor does not follow it).
        def spread = load_p75.to_f.positive? ? load_max / load_p75 : nil

        def stamp
          where = "the whole ledger (under #{RATE_MIN_SYNCS} syncs in the last #{RATE_WINDOW} days)" if whole_ledger
          "rate table of #{today}: #{syncs} sync(s)#{" — #{where}" if where}"
        end

        def lines
          return ["rate table of #{today}: no sync of #{commas(RATE_MIN_ROWS)}+ indexed passages on record"] if empty?

          [stamp,
           "  write (load_p50)    #{RunPricing.ms(load_p50)}/passage",
           "  parse (load_p90)    #{RunPricing.ms(load_p90)}/passage (when the parse cannot be measured)",
           "  index (index_p75)   #{RunPricing.ms(index_p75)}/passage",
           "  analyze (p75)       #{RunPricing.span(analyze_p75)} (#{analyzes} run(s))",
           "  worst load rate     #{RunPricing.ms(load_max)}/passage, #{format('%.1f', spread.to_f)}× the p75"]
        end

        def to_json_h
          { "today" => today.to_s, "syncs" => syncs, "whole_ledger" => whole_ledger, "load_p50" => load_p50,
            "load_p75" => load_p75, "load_p90" => load_p90, "load_max" => load_max, "index_p75" => index_p75,
            "analyze_p75" => analyze_p75, "analyzes" => analyzes }
        end

        def commas(count) = Nabu::Eta.commas(count)

        # The table computed live from +ledger+ as of +today+ (a Date).
        def self.from(ledger, today:)
          pairs = RunPricing.sync_pairs(ledger, since: today - RATE_WINDOW)
          whole = pairs.size < RATE_MIN_SYNCS
          pairs = RunPricing.sync_pairs(ledger, since: nil) if whole
          analyzes = RunPricing.analyze_seconds(ledger, since: whole ? nil : today - RATE_WINDOW)
          analyzes = RunPricing.analyze_seconds(ledger, since: nil) if analyzes.empty?
          loads = pairs.map { |pair| pair[:load] / pair[:rows] }
          index = pairs.map { |pair| pair[:index] / pair[:rows] }
          new(load_p50: RunPricing.percentile(loads, 0.5), load_p75: RunPricing.percentile(loads, 0.75),
              load_p90: RunPricing.percentile(loads, 0.9), load_max: loads.max,
              index_p75: RunPricing.percentile(index, 0.75), analyze_p75: RunPricing.percentile(analyzes, 0.75) || 0.0,
              syncs: pairs.size, analyzes: analyzes.size, today: today, whole_ledger: whole)
        end
      end

      def table?(ledger) = Store::StageTimings.table?(ledger)

      def timings(ledger) = ledger[Store::StageTimings::TABLE]

      # Each sync of RATE_MIN_ROWS+ indexed passages (its fts_append row)
      # since +since+ (a Date; nil = all), joined to its load row of the
      # JOIN_WINDOW before: [{scope:, rows:, index:, load:}].
      def sync_pairs(ledger, since:)
        return [] unless table?(ledger)

        appends = timings(ledger).where(kind: "sync", stage: "fts_append").where(Sequel[:rows] >= RATE_MIN_ROWS)
        appends = appends.where(Sequel[:finished_at] >= since.to_time) if since
        appends.order(:id).all.filter_map do |row|
          at = row[:finished_at]
          load = timings(ledger).where(kind: "sync", scope: row[:scope], stage: "load")
                                .where(Sequel[:finished_at] <= at).where(Sequel[:finished_at] >= at - JOIN_WINDOW)
                                .order(Sequel.desc(:id)).get(:seconds)
          next unless load

          { scope: row[:scope], rows: row[:rows].to_f, index: row[:seconds].to_f, load: load.to_f }
        end
      end

      def analyze_seconds(ledger, since:)
        return [] unless table?(ledger)

        rows = timings(ledger).where(kind: "sync", stage: "analyze")
        rows = rows.where(Sequel[:finished_at] >= since.to_time) if since
        rows.select_map(:seconds).map(&:to_f)
      end

      # -- the measurement -------------------------------------------------------------

      # A fetched source measured read-only: +documents+ (discover's
      # count), +sampled+ documents parsed in +parse_seconds_sampled+
      # giving +passages_sampled+ passages, +bytes_per_passage+ the
      # catalog and fulltext bytes per held passage (nil unknown);
      # +error+: why it could not be taken.
      Measure = Data.define(:documents, :sampled, :parse_seconds_sampled, :passages_sampled, :bytes_per_passage,
                            :sample_seconds, :error) do
        def initialize(documents: nil, sampled: 0, parse_seconds_sampled: 0.0, passages_sampled: 0,
                       bytes_per_passage: nil, sample_seconds: SAMPLE_SECONDS, error: nil)
          super
        end

        def self.unmeasured(reason) = new(error: reason)

        def taken? = error.nil? && sampled.to_i.positive?
        def per_document = parse_seconds_sampled / sampled
        def passages_per_document = passages_sampled.to_f / sampled
        def passages = (documents * passages_per_document).round
        def parse_seconds = documents * per_document
        def disk_bytes(count = passages) = bytes_per_passage && (count * bytes_per_passage).round

        # Discover +canonical+ through +adapter+, then parse documents in
        # SAMPLE_SEGMENTS runs spread evenly over it, each walked in
        # discover order (as the loader walks: an adapter that reads one
        # file for many documents keeps it between them — MEASURED
        # 2026-12-23: a random spread re-read a 44 MB file for every
        # document and priced a minutes-long parse at hundreds of hours)
        # for its share of +seconds+. Read-only: no catalog, no ledger, no
        # write.
        def self.take(adapter:, canonical:, seconds: SAMPLE_SECONDS, clock: MONOTONIC, bytes_per_passage: nil)
          return unmeasured("nothing fetched at #{canonical}") unless File.directory?(canonical)

          refs = adapter.discover(canonical).to_a
          return unmeasured("discover found no documents in #{canonical}") if refs.empty?

          started = clock.call
          sampled = 0
          passages = 0
          segments = [SAMPLE_SEGMENTS, refs.size].min
          share = seconds.to_f / segments
          heaviest_first = 0.0
          lone_first = nil
          segments.times do |segment|
            # A run starts only while its first document — at the heaviest
            # first seen — still fits the box (MEASURED 2026-12-23: four
            # runs each opening on a 44 MB file took 1m09s of a 60 s box).
            # (No clock read of its own: the first document's time is taken
            # from the reads the walk makes anyway.)
            opened = clock.call
            heaviest_first = [heaviest_first, opened - lone_first].max if lone_first
            lone_first = nil
            break if segment.positive? && opened - started + heaviest_first > seconds

            first = refs.size * segment / segments
            last = (refs.size * (segment + 1) / segments) - 1
            (first..last).each do |index|
              if index > first
                elapsed = clock.call - opened
                heaviest_first = [heaviest_first, elapsed].max if index == first + 1
                break if elapsed >= share
              end

              sampled += 1
              passages += parsed_passages(adapter, refs[index])
            end
            lone_first = opened if first == last
          end
          new(documents: refs.size, sampled: sampled, parse_seconds_sampled: clock.call - started,
              passages_sampled: passages, bytes_per_passage: bytes_per_passage, sample_seconds: seconds)
        rescue Nabu::Error, SystemCallError, NotImplementedError => e
          unmeasured("#{e.class.name.split('::').last}: #{e.message.lines.first&.chomp}")
        end

        # A document skipped by rule or quarantined counts with no passages.
        def self.parsed_passages(adapter, ref)
          document = adapter.parse(ref)
          document.respond_to?(:passages) ? document.passages.size : 0
        rescue Nabu::ParseError, Nabu::DocumentSkipped
          0
        end

        def describe
          return "not measured (#{error})" unless taken?

          "parse sampled #{RunPricing.span(parse_seconds_sampled)} over #{Nabu::Eta.commas(sampled)} of " \
            "#{Nabu::Eta.commas(documents)} documents"
        end
      end

      MONOTONIC = -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }

      # -- the prices ------------------------------------------------------------------

      # A load's price: a re-load when the ledger holds a load row for
      # +slug+, else a first load. +passages+: the caller's count, used
      # only when the measurement could not be taken. +index+: the index
      # step's IndexForecast when one could be scaled (a crawl's measured
      # backlog), else nil.
      # +added+: the documents a crawl fetched since the last load (the
      # load's backlog), when measured.
      def load(ledger:, slug:, measure:, rates:, passages: nil, index: nil, added: nil)
        last = last_row(ledger, slug, "load")
        return first_load(slug: slug, measure: measure, rates: rates, passages: passages) if last.nil?

        reload(ledger: ledger, slug: slug, last: last, measure: measure, rates: rates, passages: passages,
               index: index, added: added)
      end

      # A first load: parse + P × load_p50 (the write allowance) + P ×
      # index_p75 + analyze_p75; the parse measured, or — when it could
      # not be — P × load_p90 over the caller's passages.
      def first_load(slug:, measure:, rates:, passages: nil)
        if rates.empty?
          return Price.new(seconds: nil, note: "first load: no rate table — the ledger holds no sync of " \
                                               "#{commas(RATE_MIN_ROWS)}+ indexed passages; asked whatever its size",
                           changes: changes(measure, passages))
        end

        count, parse, parse_words = first_parse(slug, measure, rates, passages)
        write = count * rates.load_p50
        index = count * rates.index_p75
        seconds = parse + write + index + rates.analyze_p75
        Price.new(seconds: seconds, changes: changes(measure, count),
                  note: "first load: #{parse_words} → #{span(parse)}; write #{ms(rates.load_p50)} × " \
                        "#{commas(count)}; index #{ms(rates.index_p75)} × #{commas(count)}; analyze " \
                        "#{span(rates.analyze_p75)} (#{rates.stamp})")
      end

      def first_parse(slug, measure, rates, passages)
        return [measure.passages, measure.parse_seconds, measure.describe] if measure.taken?
        if passages.nil? || passages.to_i <= 0
          raise Unpriced, "#{slug}: the parse could not be measured (#{measure.error}) — give the passages it " \
                          "loads with --passages N; it is then priced at the 90th-percentile rate"
        end

        count = passages.to_i
        [count, count * rates.load_p90,
         "parse not measured (#{measure.error}): the 90th-percentile rate #{ms(rates.load_p90)} × #{commas(count)}"]
      end

      # A re-load: the scope's last sync — its load stage scaled by the
      # documents measured now, its other stages but the index and
      # analyze as recorded — plus the index step and analyze_p75.
      def reload(ledger:, slug:, last:, measure:, rates:, passages: nil, index: nil, added: nil)
        load_seconds, load_words = scaled_load(last, measure, ledger: ledger, slug: slug, added: added)
        others = last_sync_stages(ledger, slug, last[:id])
        other_seconds = others.sum { |row| row[:seconds].to_f }
        index_seconds, index_words, whole = index_step(ledger, slug, measure, rates, passages, index)
        analyze = rates.empty? ? 0.0 : rates.analyze_p75
        seconds = load_seconds + other_seconds + index_seconds + analyze
        stages = others.map { |row| "#{row[:stage]} #{span(row[:seconds])}" }
        note = "re-load: #{load_words}; #{stages.empty? ? 'no other stage' : stages.join(' + ')} (the last sync, " \
               "#{day(last[:finished_at])}); index #{index_words}; analyze " \
               "#{rates.empty? ? 'not on record' : "#{span(analyze)} (#{rates.stamp})"}"
        count = measure.taken? ? measure.passages : passages
        Price.new(seconds: seconds, note: note, whole_index: whole, changes: changes(measure, count))
      end

      # The load stage of a re-load. With the documents it will write known
      # (+added+: the backlog a crawl fetched since the last load) and the
      # source's recorded loads fitted (LoadCost), the fit prices the
      # documents read and written apart; else the last load scaled by the
      # documents read now — measured, or the last count plus +added+ when
      # no measurement was taken (a queued load started by its id); else
      # the last run, said so.
      def scaled_load(last, measure, ledger: nil, slug: nil, added: nil)
        recorded = "load #{span(last[:seconds])}"
        held = last[:rows].to_i
        read = if measure.taken? then measure.documents
               elsif added && held.positive? then held + added
               end
        fit = read && added && ledger && LoadCost.fit(ledger, slug: slug)
        if fit
          seconds = fit.seconds(read: read, written: added)
          return [seconds, "load #{span(seconds)} for #{commas(read)} documents read and the #{commas(added)} " \
                           "fetched since written (#{fit.describe})"]
        end
        if !measure.taken? && read
          seconds = last[:seconds].to_f * read / held
          return [seconds, "#{recorded} over #{commas(held)} documents scaled to #{commas(read)} (those + the " \
                           "#{commas(added)} fetched since) = #{span(seconds)}"]
        end
        unless measure.taken? && last[:rows].to_i.positive?
          why = measure.taken? ? "the last run recorded no document count" : "not measured: #{measure.error}"
          return [last[:seconds].to_f, "#{recorded} (the last run, not scaled — #{why})"]
        end

        seconds = last[:seconds].to_f * measure.documents / last[:rows]
        [seconds, "#{recorded} over #{commas(last[:rows])} documents scaled to #{commas(measure.documents)} = " \
                  "#{span(seconds)}"]
      end

      # [seconds, words, whole_index] of a re-load's index step: the
      # scalable forecast when one was taken; else the scope's last
      # ROW-COUNTED index write (fts_append / fts_rewrite — the rows it
      # wrote are on it); else the passages × index_p75. A slice timing
      # that carries no rows (the older whole-slice grain) is never a
      # price.
      def index_step(ledger, slug, measure, rates, passages, index)
        if index&.scalable?
          require_relative "../index_preflight"
          stages = Nabu::IndexPreflight.price_load_index(ledger, slug: slug, forecast: index.forecast)
          whole = stages.any? { |stage| stage.stage == Nabu::IndexPreflight::SHADOW_STAGE }
          seconds = stages.sum(&:seconds)
          return [seconds, "#{span(seconds)} (the forecast #{index.forecast.write.path} of " \
                           "~#{commas(index.added_rows)} rows)", whole]
        end

        unit = last_unit(ledger, slug)
        if unit
          return [unit[:seconds].to_f, "#{span(unit[:seconds])} (its last index write: #{commas(unit[:rows])} rows " \
                                       "#{unit[:stage]}, #{day(unit[:finished_at])})", false]
        end

        count = measure.taken? ? measure.passages : passages
        return [0.0, "not priced (no row-counted index write on record and no passage count)", false] if
          count.nil? || rates.empty?

        seconds = count * rates.index_p75
        [seconds, "#{ms(rates.index_p75)} × #{commas(count)} (no row-counted index write on record for #{slug})",
         false]
      end

      # The latest row of +stage+ for +slug+ under kind sync, with its id.
      def last_row(ledger, slug, stage)
        return nil unless table?(ledger)

        timings(ledger).where(kind: "sync", scope: slug, stage: stage).order(Sequel.desc(:id))
                       .select(:id, :stage, :seconds, :rows, :finished_at).first
      end

      # The latest row-counted index write unit of +slug+.
      def last_unit(ledger, slug)
        return nil unless table?(ledger)

        timings(ledger).where(kind: "sync", scope: slug, stage: UNIT_STAGES).where(Sequel[:rows] >= 1)
                       .order(Sequel.desc(:id)).select(:id, :stage, :seconds, :rows, :finished_at).first
      end

      # The stages the sync whose load row is +load_id+ recorded after it
      # (latest per stage), less fetch, load, analyze and the index.
      def last_sync_stages(ledger, slug, load_id)
        rows = timings(ledger).where(kind: "sync", scope: slug).where(Sequel[:id] > load_id)
                              .exclude(stage: NOT_SUMMED).order(:id).all
        rows.group_by { |row| row[:stage] }.map { |_, group| group.last }.sort_by { |row| row[:id] }
      end

      def day(time) = time.respond_to?(:strftime) ? time.strftime("%Y-%m-%d") : time.to_s[0, 10]

      def changes(measure, count)
        out = {}
        out["documents"] = measure.documents if measure&.documents
        out["passages"] = count.to_i if count
        bytes = measure&.bytes_per_passage && count && (count * measure.bytes_per_passage).round
        out["disk_bytes"] = bytes if bytes
        out["note"] = "measured #{measure.describe}" if measure&.taken?
        out["note"] = "not measured: #{measure.error}" if measure && !measure.taken? && measure.error
        out
      end

      # A crawl: per lane, remaining × the per-item pace of its last slice
      # (elapsed / requests), else × its declared delay plus its declared
      # answer time (Spec#answer_seconds, a lane of slow batches) — a lane
      # never sliced counts its remaining from its held list (+listed+), so
      # a read of known size is priced items × (delay + answer). +lanes+:
      # [{name:, remaining:, elapsed:, requests:, delay:, answer:, listed:,
      # unlisted:}]. No lane with a known remaining = no price (it always
      # asks).
      def crawl(slug:, lanes:)
        known = lanes.reject { |lane| lane[:remaining].nil? }
        if known.empty?
          note = if lanes.any? && lanes.all? { |lane| lane[:unlisted] }
                   "crawl: its list is not held: a start fetches it first (one request) and prices it — " \
                     "no price until then"
                 else
                   "crawl: no lane's remaining is on record — asked whatever its size"
                 end
          return Price.new(seconds: nil, note: note,
                           changes: { "note" => "fetches into canonical/#{slug}; nothing loads by itself" })
        end

        parts = known.map do |lane|
          pace = lane[:requests].to_i.positive? ? lane[:elapsed].to_f / lane[:requests] : nil
          answer = lane[:answer].to_f
          per = pace || (lane[:delay].to_f + answer)
          words = if pace
                    "#{format('%.2f', pace)} s/item (its last slice)"
                  elsif answer.positive?
                    "#{format('%g', lane[:delay].to_f)} s declared delay + #{format('%g', answer)} s declared answer"
                  else
                    "#{format('%g', per)} s declared delay"
                  end
          words += " (the held list)" if lane[:listed]
          [lane[:remaining] * per, "#{lane[:name]} #{commas(lane[:remaining])} × #{words}"]
        end
        unknown = lanes.size - known.size
        note = "crawl: #{parts.map(&:last).join(' + ')}#{"; #{unknown} lane(s) with no remaining on record" if
          unknown.positive?}"
        Price.new(seconds: parts.sum(&:first), note: note,
                  changes: { "remaining" => known.sum { |lane| lane[:remaining] },
                             "note" => "fetches into canonical/#{slug} at its declared pace" })
      end

      # A command kind's price beside the ledger reader's +priced+ (a
      # Price): when that has none, +count+ passages × the slowest
      # recorded rate of +kind+; with neither, no price.
      def command(ledger:, kind:, priced:, count: nil)
        return priced.with(changes: priced.changes || command_changes(kind, count)) if priced.priced?

        rate = slowest_rate(ledger, kind)
        if rate && count
          seconds = rate * count
          return Price.new(seconds: seconds, changes: command_changes(kind, count),
                           note: "#{kind}: the slowest recorded #{kind} rate #{ms(rate)} × #{commas(count)} passages " \
                                 "(#{priced.note})")
        end

        Price.new(seconds: nil, changes: command_changes(kind, count),
                  note: "no rate of this kind on record — asked whatever its size (#{priced.note})")
      end

      def command_changes(kind, count)
        count ? { "passages" => count.to_i, "note" => "#{kind} over #{commas(count)} passages" } : { "note" => kind }
      end

      def slowest_rate(ledger, kind)
        return nil unless table?(ledger)

        timings(ledger).where(kind: kind).where(Sequel[:rows] >= 1).select_map(%i[seconds rows])
                       .map { |seconds, rows| seconds.to_f / rows }.max
      end

      # -- the rule ------------------------------------------------------------------------

      # Ask when there is no price, or when the price passes +line+ and
      # the tally with it passes +budget+.
      def ask?(price:, tally:, line: ASK_LINE, budget: PHASE_BUDGET)
        price.seconds.nil? || (price.seconds > line && tally + price.seconds > budget)
      end

      def decide(price:, tally:, line: ASK_LINE, budget: PHASE_BUDGET)
        ask = ask?(price: price, tally: tally, line: line, budget: budget)
        Decision.new(ask: ask, price: price, tally: tally, budget: budget,
                     why: why(price, tally, line, budget, ask))
      end

      def why(price, tally, line, budget, ask)
        return price.note if price.seconds.nil?
        return "priced under the line (~#{span(price.seconds)})" unless price.seconds > line

        head = "priced #{span(price.seconds)}, over the #{span(line)} line"
        return "#{head}; the phase budget for longer jobs is 0" if ask && budget.zero?
        if ask && price.seconds > budget
          return "#{head} and over the phase allowance for longer jobs (#{span(budget)}) by itself"
        end
        if ask
          return "#{head}; the phase allowance for longer jobs (#{span(budget)}) would be passed — " \
                 "#{span(tally)} already started unasked since the last gate"
        end

        "#{head}, inside the phase allowance (#{span(tally + price.seconds)} of #{span(budget)})"
      end

      # The limit a run is stopped at: LIMIT_FACTOR × +estimate+, at
      # least LIMIT_FLOOR, rounded up to LIMIT_STEP.
      def limit_for(estimate)
        raw = [LIMIT_FACTOR * estimate.to_f, LIMIT_FLOOR].max
        (raw / LIMIT_STEP).ceil * LIMIT_STEP
      end

      # The limit for +price+ and the caller's +given+ seconds (nil =
      # none): the formula, or the caller's when lower; a caller's above
      # it is refused. With no price, the caller's limit is required.
      # Returns [seconds, reason in words].
      def limit(price:, given: nil)
        if price.seconds.nil?
          raise Unpriced, "#{price.note} — give the limit it asks with --hours N" if given.nil?

          return [given.to_f, "asked by the loop (no price to take 3× of)"]
        end

        formula = limit_for(price.seconds)
        if given && given.to_f > formula + 1e-6
          raise Unpriced, "the limit may be at most #{LIMIT_FACTOR}× the price (~#{span(price.seconds)} → " \
                          "#{span(formula)}); --hours #{format('%g', given / 3600.0)} is over it"
        end
        return [given.to_f, "asked by the loop: under the #{LIMIT_FACTOR}× limit of #{span(formula)}"] if given

        [formula, limit_reason(price.seconds, formula)]
      end

      def limit_reason(estimate, formula)
        if LIMIT_FACTOR * estimate < LIMIT_FLOOR
          return "the #{span(LIMIT_FLOOR)} floor (#{LIMIT_FACTOR}× the estimate of #{span(estimate)} is under it); " \
                 "the run is stopped cleanly there"
        end

        # The factor is fixed; the sentence cites no measured rate it does
        # not follow (the worst load rate is in `runs price --rates`).
        rounded = formula > (LIMIT_FACTOR * estimate) + 1 ? ", rounded up to #{span(formula)}" : ""
        "#{LIMIT_FACTOR}× the estimate of #{span(estimate)}#{rounded}; the run is stopped cleanly there"
      end

      # The seconds of over-the-line jobs the loop started without asking
      # (run cards started by the loop under no request, priced over
      # +line+) since +since+ (nil = every card). A card the loop primed
      # whose process has not begun yet (still queued, no start time)
      # counts too: a second start a moment later must see the first. A
      # paced crawl never counts: it only fetches and draws on no
      # allowance (the owner's ruling of 2027-01-01).
      def tally(cards:, since:, line: ASK_LINE)
        unasked = cards.select do |card|
          card.kind != "crawl" && card.started_by == "loop" && card.approval.nil? &&
            card.price_seconds.to_f > line && counted?(card, since)
        end
        unasked.sum { |card| card.price_seconds.to_f }
      end

      def counted?(card, since)
        return since.nil? || card.started_at >= since if card.started_at

        card.queued?
      end

      # The fields a priced card carries (RunApprovals#reprice! /
      # #request!): estimate, basis, changes, limit, its reason, why asked,
      # and the priced stamp. A card the price puts under the line keeps
      # its ask and says so.
      def card_fields(price:, decision:, limit:, limit_reason:, at:, asked: true)
        why = decision.why
        if asked && !decision.ask
          why = "priced under the line today (~#{span(price.seconds)}); kept because the owner has not answered"
        end
        { "estimate_seconds" => price.seconds&.to_f, "basis" => price.note, "changes" => price.changes || {},
          "limit_seconds" => limit.to_f, "limit_reason" => limit_reason, "why_asked" => why,
          "priced" => { "at" => at.utc.iso8601, "rule_version" => RULE_VERSION, "under_line" => !decision.ask } }
      end

      # -- the box's own pricer ----------------------------------------------------------

      # Prices a job on this box: the ledger, the fetched tree, the
      # crawl ledgers and the cheap census — read-only, through short
      # handles. Every reader is a seam (the suite plants them).
      class Pricer
        def initialize(config:, registry:, ledger: nil, sample: nil, lanes: nil, census: nil, backlog: nil,
                       index_forecast: nil, today: nil)
          @config = config
          @registry = registry
          @ledger = ledger || -> { default_ledger }
          @sample = sample || ->(slug) { default_sample(slug) }
          @lanes = lanes || ->(slug) { default_lanes(slug) }
          @census = census || ->(kind, scope) { default_census(kind, scope) }
          @backlog = backlog || ->(slug) { default_backlog(slug) }
          @index_forecast = index_forecast || ->(slug, added) { default_index_forecast(slug, added) }
          @today = today || Date.today
        end

        # The rate table, read once per pricer.
        def rates = @rates ||= with_ledger { |ledger| RateTable.from(ledger, today: @today) }

        # +passages+: the caller's count (a load whose parse cannot be
        # measured; the passages a command run is bounded to).
        def price(kind:, scope:, passages: nil)
          case kind
          when "load" then load_price(scope, passages)
          when "crawl" then RunPricing.crawl(slug: scope, lanes: @lanes.call(scope))
          when "sync" then sync_price(scope)
          else command_price(kind, scope, passages)
          end
        end

        private

        def load_price(slug, passages)
          added = @backlog.call(slug)
          index = added && @index_forecast.call(slug, added)
          measure = @sample.call(slug)
          with_ledger do |ledger|
            RunPricing.load(ledger: ledger, slug: slug, measure: measure, rates: rates, passages: passages,
                            index: index, added: added)
          end
        end

        # A fetching sync: the adapter's declared read (LongRuns.sync_price).
        def sync_price(slug)
          require_relative "long_runs"
          entry = @registry[slug] or return Price.new(seconds: nil, note: "unpriced — unknown source: #{slug}")
          LongRuns.sync_price(entry)
        end

        def command_price(kind, scope, passages)
          require_relative "long_runs"
          count = @census.call(kind, scope)
          count = [count, passages].compact.min if passages
          with_ledger do |ledger|
            priced = LongRuns.command_price(ledger, kind: kind, scope: scope, owed: count)
            RunPricing.command(ledger: ledger, kind: kind, priced: priced, count: count)
          end
        end

        def with_ledger
          ledger = @ledger.call
          yield ledger
        ensure
          ledger&.disconnect
        end

        def default_ledger
          path = @config.history_path
          File.file?(path) ? Nabu::Store.connect(path, readonly: true) : nil
        end

        def default_sample(slug)
          entry = @registry[slug] or return Measure.unmeasured("unknown source: #{slug}")
          Measure.take(adapter: entry.build_adapter, canonical: File.join(@config.canonical_dir, slug),
                       bytes_per_passage: bytes_per_passage)
        rescue Nabu::Error => e
          Measure.unmeasured(e.message)
        end

        # The catalog and fulltext bytes per held passage (O(1): the file
        # sizes over the source_aggregates total); nil when unknown.
        def bytes_per_passage
          paths = [@config.catalog_path, @config.fulltext_path]
          return nil unless paths.all? { |path| File.file?(path) }

          catalog = Nabu::Store.connect(@config.catalog_path, readonly: true)
          return nil unless Nabu::Store::SourceAggregates.available?(catalog)

          total = catalog[Nabu::Store::SourceAggregates::TABLE].sum(:passages_count).to_i
          total.positive? ? paths.sum { |path| File.size(path) }.to_f / total : nil
        ensure
          catalog&.disconnect
        end

        # The crawl lanes' last slices, from the crawl ledgers; a lane with
        # no slice on record is counted from its held list, read offline
        # (+listed+: the remaining is the list's ids neither held nor
        # ledgered) — as is a lane whose last slice ran over an empty
        # census. A lane holding no list whose adapter fetches one at
        # crawl start is +unlisted+ (the start fetches it, then prices it).
        def default_lanes(slug)
          entry = @registry[slug] or return []
          adapter = entry.build_adapter
          return [] unless adapter.respond_to?(:paced_crawls)

          seeds = Nabu::PacedCrawl.seeds_census?(adapter)
          adapter.paced_crawls(File.join(@config.canonical_dir, slug)).map do |name, engine|
            slice = engine.last_slice
            # A slice over an empty census (run before the list was held)
            # counted no cone: its zero remaining is no record.
            slice = {} unless slice.is_a?(Hash) && slice["census"] != 0
            lane = { name: name.to_s, remaining: slice.dig("remaining", "after"), elapsed: slice["elapsed"],
                     requests: slice["requests"], delay: engine.spec.delay, answer: engine.spec.answer_seconds }
            lane[:remaining].nil? ? lane.merge(listed_remaining(engine, seeds)) : lane
          end
        rescue Nabu::Error, JSON::ParserError
          []
        end

        def listed_remaining(engine, seeds)
          return { unlisted: seeds } if engine.universe_empty?

          { remaining: engine.diagnose.remaining_count, listed: true, elapsed: nil, requests: nil }
        rescue SystemCallError
          { unlisted: seeds }
        end

        def default_census(kind, _scope)
          return nil unless kind == "embed" && File.file?(@config.catalog_path)

          require_relative "embed_backlog"
          catalog = Nabu::Store.connect(@config.catalog_path, readonly: true)
          vectors = Nabu::Store.connect(@config.vectors_path, readonly: true) if File.file?(@config.vectors_path)
          EmbedBacklog.count(catalog: catalog, vectors: vectors, slugs: @registry.embed_slugs)&.unembedded
        ensure
          vectors&.disconnect
          catalog&.disconnect
        end

        def default_backlog(slug)
          require_relative "long_runs"
          LongRuns.unloaded_backlog(@config, @registry, slug)
        rescue Nabu::Error, SystemCallError
          nil
        end

        def default_index_forecast(slug, added)
          require_relative "long_runs"
          LongRuns.index_forecast(@config, slug: slug, added: added)
        end
      end
    end
  end
end
