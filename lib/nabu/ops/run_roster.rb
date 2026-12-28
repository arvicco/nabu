# frozen_string_literal: true

require "time"

require_relative "../errors"
require_relative "../eta"
require_relative "../paced_crawl"
require_relative "../process_probe"
require_relative "run_cards"
require_relative "run_approvals"
require_relative "trickle"
require_relative "run_roster_table"

module Nabu
  module Ops
    # The ROSTER of every known paced long run: one row per registered
    # source whose adapter declares paced crawls (#paced_crawls — the seam
    # the trickle runner drives), whatever this box holds for it. Behind
    # `bin/nabu runs roster` and `rake trickle:status`: a table at a glance
    # (RunRoster.table, the default), the two-line form behind --detail
    # (RunRoster.render), one source in full (RunRoster.detail).
    #
    # Read from declarations, ledgers and state files only — quasi-instant,
    # never a scan of canonical/ (no engine's universe or held? oracle is
    # ever asked) and nothing written:
    #
    #   state      running — the trickle pidfile's process is alive;
    #              suspended — a lane's Schedule declares +suspended:+;
    #              parked — a lane's Schedule declares +parked:+ (the
    #              operator's word, not upstream's state);
    #              complete — every lane's persisted last slice (the crawl
    #              ledger's last_slice) records the cone's end, no release
    #              reopened it and none declared is pending;
    #              died — a pidfile whose process is gone (the runner
    #              removes its pidfile when it ends);
    #              stopped — the runner ended, its reason the SUMMARY line's
    #              own (Trickle::Control::SUMMARY_REASON_RE);
    #              idle — no trickle state, but the crawl ledger holds
    #              slices (sync / rail steps crawled it);
    #              never-run — neither.
    #   held, remaining  summed over the lanes' last slices (nil = unknown:
    #              some lane has none). A running crawl whose log carries
    #              numbers newer than the ledger (a BEAT line mid-slice)
    #              reads them instead, on a one-lane source only.
    #   last event the newer of the log's last stamped event
    #              (Trickle::Control.tail) and the newest lane's last slice.
    #   approval   the newest unrevoked written crawl approval for the slug
    #              (RunApprovals#matching), in force or spent.
    #   commands   start: `bin/nabu runs start crawl SLUG` unless running,
    #              suspended or complete (no_start says why); stop, when
    #              live: `bin/nabu runs stop ID` (its run card), or the
    #              rake stop for a trickle started before run cards.
    #   index      the source's fulltext slice when it is NOT current:
    #              pending (a killed or crashed index step left its
    #              marker) or behind (loaded rows the index lacks) — two
    #              cheap probes: the pending marker's one-row lookup
    #              (Store::Indexer.slice_pending?) and slice_behind?, which
    #              finds the source's highest live passage id from its
    #              document rows and index lookups (never a count or a walk
    #              of its passages) and looks it up in the index. A loaded
    #              source whose slice is either never reads "all loaded":
    #              the row says which, and names the one command that
    #              heals it (HEAL).
    class RunRoster
      START = "bin/nabu runs start crawl %<slug>s"
      STOP = "bin/nabu runs stop %<id>s"
      STOP_CARDLESS = 'bundle exec rake "trickle:stop[%<slug>s]"'

      # Display order: live, then ended, then never run, then the ones no
      # start applies to.
      ORDER = { "running" => 0, "stopped" => 1, "died" => 1, "never-run" => 2, "idle" => 2, "complete" => 3,
                "suspended" => 3, "parked" => 3 }.freeze
      LABELS = { "running" => "running", "stopped" => "stopped", "died" => "died", "idle" => "idle",
                 "never-run" => "never run", "complete" => "complete", "suspended" => "suspended",
                 "parked" => "parked" }.freeze
      LOGGED_RE = /held (\d+), remaining (\d+)/
      HEAL = "bin/nabu index refresh %<slug>s"

      # const: the paced long runs the runner cannot run — sources that pace
      # their own fetch outside the paced-crawl declaration, each with why
      # (architecture §19, "Off the rail, by shape"); a fetching sync reads
      # them. Named on the roster in a block of their own, never as rows.
      OFF_RAIL = {
        "nb-no" => "a three-stage tree per item (record, page list, pages), ledgered per item",
        "vakk" => "a three-stage tree per text (info page, first page, its pages), ledgered per text",
        "ctilc" => "one listing-driven pass over every missing work, no slice and no refusal ledger",
        "lotsawa-house" => "the tail of a full catalogue walk, no slice and no ledger"
      }.freeze
      OFF_RAIL_HEAD = "paced, not runnable here — each paces its own fetch, read by `bin/nabu sync SLUG`:"

      # One paced lane's last ledgered slice (all nil but the name when the
      # ledger holds none); +added+: what that slice landed.
      # +census+: the slice's universe size (nil when the ledger predates it).
      # +done+: PacedCrawl.cone_done? of the slice, and no declared release
      # pending (+remaining+ then counts the ids a pending release hands back).
      Lane = Data.define(:name, :last_slice_at, :classification, :held, :added, :remaining, :census, :done) do
        def initialize(name:, last_slice_at: nil, classification: nil, held: nil, added: nil, remaining: nil,
                       census: nil, done: false)
          super
        end

        def to_json_h
          { "name" => name, "last_slice_at" => last_slice_at&.utc&.iso8601, "classification" => classification,
            "held" => held, "added" => added, "remaining" => remaining }
        end
      end

      # The time-left note approval_for writes ("1h28m left").
      LEFT_NOTE = /\A(.+) left\z/

      Approval = Data.define(:id, :in_force, :note) do
        def to_json_h = to_h.transform_keys(&:to_s)
      end

      # +unloaded+: the source's unloaded backlog (LoadBacklog::Measure,
      # nil = unmeasured); +load_command+: the load to start when it is
      # positive and no crawl runs (a running crawl loads itself).
      # +index_state+: "pending" / "behind" when the source's fulltext
      # slice is not current (nil = current, or not probed); +heal_command+
      # the command that heals it.
      Row = Data.define(:slug, :state, :pid, :reason, :held, :remaining, :counts_from, :lanes, :last_event,
                        :last_event_at, :approval, :run_card, :log, :start_command, :stop_command, :no_start,
                        :unloaded, :load_command, :index_state, :heal_command) do
        def initialize(unloaded: nil, load_command: nil, index_state: nil, heal_command: nil, **rest) = super

        def to_json_h
          { "slug" => slug, "state" => state, "pid" => pid, "reason" => reason, "held" => held,
            "remaining" => remaining, "counts_from" => counts_from, "lanes" => lanes.map(&:to_json_h),
            "last_event" => last_event, "last_event_at" => last_event_at&.utc&.iso8601,
            "approval" => approval&.to_json_h, "run_card" => run_card, "log" => log,
            "start_command" => start_command, "stop_command" => stop_command, "no_start" => no_start,
            "unloaded" => unloaded&.unloaded, "unloaded_exact" => unloaded&.exact,
            "last_load_at" => last_load_text, "load_command" => load_command, "index_state" => index_state,
            "heal_command" => heal_command }
        end

        def last_load_text
          at = unloaded&.last_load_at
          at&.utc&.iso8601
        end
      end

      LOAD = "bin/nabu runs start load %<slug>s"

      # +ledger+: a callable returning a read-only run-ledger handle (nil
      # when the box has none — nothing ever loaded); nil = the backlog is
      # not measured. Handles are disconnected here. +index_state+: a
      # callable slug → "pending" / "behind" / nil (RunRoster.index_reader);
      # nil = the slices are not probed. +documents+: a callable slug →
      # the catalog's live document count for the source, nil unknown
      # (RunRoster.documents_reader) — it bounds a backlog that has no held
      # count from before the last load (LoadBacklog.measure); nil = unread.
      # +refreshes+: a callable returning the index refreshes owed, as
      # [[slug, "pending" | "behind"]] (RunRoster.refresh_reader); nil = unread.
      def initialize(registry:, canonical_dir:, local_dir:, alive: ProcessProbe.method(:alive?), ledger: nil,
                     index_state: nil, documents: nil, refreshes: nil)
        @refreshes = refreshes
        @registry = registry
        @canonical_dir = canonical_dir
        @local_dir = local_dir
        @alive = alive
        @last_load = ledger && LoadBacklog.last_load_reader(ledger)
        @index_state = index_state
        @documents = documents
      end

      # The source's live document count from its source_aggregates row
      # (one indexed lookup, never a count of documents), through a short
      # read-only handle per call; nil when the box has no catalog, the
      # catalog no aggregates table, or the source no row.
      def self.documents_reader(catalog_path:)
        lambda do |slug|
          next nil unless File.file?(catalog_path)

          catalog = Store.connect(catalog_path, readonly: true)
          next nil unless Store::SourceAggregates.available?(catalog)

          catalog[Store::SourceAggregates::TABLE]
            .join(:sources, id: :source_id).where(Sequel[:sources][:slug] => slug).get(:documents_count)
        ensure
          catalog&.disconnect
        end
      end

      # The index refreshes this box owes, as [[slug, state]] sorted by
      # slug: every registered source whose slice marker reads pending (one
      # read of the marker table), and every deferred-index source whose
      # slice is behind the catalog (one probe each — the few that defer).
      # Empty when the box has no fulltext index or no catalog.
      def self.refresh_reader(fulltext_path:, catalog_path:, registry:)
        lambda do
          next [] unless File.file?(fulltext_path) && File.file?(catalog_path)

          fulltext = Store.connect_fulltext(fulltext_path, readonly: true)
          catalog = Store.connect(catalog_path, readonly: true)
          pending = if fulltext.table_exists?(Store::Indexer::SLICE_REFRESHES_TABLE)
                      fulltext[Store::Indexer::SLICE_REFRESHES_TABLE].where(finished_at: nil).distinct
                                                                     .select_map(:slug)
                    else
                      []
                    end
          pending = pending.select { |slug| registry[slug]&.source? }
          behind = registry.each_source.select(&:index_deferred?).map(&:slug) - pending
          behind = behind.select { |slug| Store::Indexer.slice_behind?(fulltext, catalog, slug) }
          (pending.map { |slug| [slug, "pending"] } + behind.map { |slug| [slug, "behind"] }).sort
        ensure
          catalog&.disconnect
          fulltext&.disconnect
        end
      end

      # The index refreshes owed (+refreshes+), [] when unread.
      def refreshes = @refreshes ? @refreshes.call : []

      # The block naming them, each with its run; "" when none.
      def self.refresh_block(pairs)
        return "" if pairs.empty?

        width = [pairs.map { |slug, _| slug.size }.max, 20].max
        lines = pairs.map do |slug, state|
          format("  %-#{width}s %-8s bin/nabu runs start index %s", slug, state, slug)
        end
        "index refreshes owed — each source's index slice, run on its own (the price: bin/nabu runs price index " \
          "SLUG):\n#{lines.join("\n")}\n"
      end

      # The slice probe over this box's stores (the index column note),
      # through short read-only handles per call; nil (current) when the
      # box has no fulltext index or no catalog.
      def self.index_reader(fulltext_path:, catalog_path:)
        lambda do |slug|
          next nil unless File.file?(fulltext_path) && File.file?(catalog_path)

          fulltext = Store.connect_fulltext(fulltext_path, readonly: true)
          catalog = Store.connect(catalog_path, readonly: true)
          if Store::Indexer.slice_pending?(fulltext, slug) then "pending"
          elsif Store::Indexer.slice_behind?(fulltext, catalog, slug) then "behind"
          end
        ensure
          catalog&.disconnect
          fulltext&.disconnect
        end
      end

      # Every paced-crawl source's row, in display order (ORDER, then slug).
      def rows
        @rows ||= paced_entries.map { |entry| build_row(entry) }
                               .sort_by { |row| [ORDER.fetch(row.state), row.slug] }
      end

      # One source's row; nil when +slug+ is no paced-crawl source.
      def row(slug) = rows.find { |each| each.slug == slug }

      def slugs = rows.map(&:slug)

      # The registered sources of OFF_RAIL, as [slug, reason] in its order.
      def off_rail = OFF_RAIL.select { |slug, _| @registry[slug]&.source? }.to_a

      # The block that closes the roster's table and detail; "" when none.
      def self.off_rail_block(pairs)
        return "" if pairs.empty?

        width = [pairs.map { |slug, _| slug.size }.max, 20].max
        "#{OFF_RAIL_HEAD}\n#{pairs.map { |slug, reason| format("  %-#{width}s %s", slug, reason) }.join("\n")}\n"
      end

      # The answer to `runs roster SLUG` for one of them, or nil.
      def off_rail_note(slug)
        reason = off_rail.to_h[slug] or return nil
        "#{slug} paces its own fetch, off the paced-crawl runner: #{reason} — read it with `bin/nabu sync #{slug}`"
      end

      # The roster's one-line summary: how many crawls, how many per state.
      def self.summary_line(rows)
        counts = rows.map(&:state).tally
        summary = LABELS.filter_map { |state, label| "#{counts[state]} #{label}" if counts[state] }
        "paced crawls: #{rows.size} declared#{" — #{summary.join(', ')}" unless rows.empty?}"
      end

      # The roster at a glance: one table row per source, cut to +width+
      # (RunRoster::Table) — the default of `runs roster` and `rake
      # trickle:status`.
      def self.table(rows, width: Table::DEFAULT_WIDTH) = Table.render(rows, width: width)

      # The roster in detail (`runs roster --detail`): the summary line,
      # then two lines per source (the state line; the command and the last
      # event or reason).
      def self.render(rows)
        width = [rows.map { |row| row.slug.size }.max || 0, 20].max
        lines = [summary_line(rows)]
        rows.each do |row|
          lines << format("  %-#{width}s %-20s %-36s approval: %s", row.slug, state_text(row), counts_text(row),
                          approval_text(row.approval, row)).rstrip
          lines << "      #{[command_text(row), event_text(row)].compact.join(' · ')}"
        end
        "#{lines.join("\n")}\n"
      end

      # One source in full: label: value lines.
      def self.detail(row)
        pairs = [["source", row.slug], ["state", state_text(row)], ["reason", row.reason || "—"],
                 ["held", counts_text(row)], *row.lanes.map { |lane| ["lane #{lane.name}", lane_text(lane)] },
                 ["last event", row.last_event ? "#{stamp(row.last_event_at)}: #{row.last_event}" : "—"],
                 ["approval", approval_text(row.approval, row)], ["run card", row.run_card || "—"],
                 ["log", row.log || "—"],
                 ["start", row.start_command || "—"], ["stop", row.stop_command || "—"]]
        pairs << ["no start", row.no_start] if row.no_start
        pairs << ["unloaded", row.unloaded.describe] if row.unloaded
        pairs << ["load", row.load_command] if row.load_command
        pairs << ["index", "#{index_text(row)} — heal: #{row.heal_command}"] if row.index_state
        width = pairs.map { |label, _| label.size }.max + 2
        "#{pairs.map { |label, value| format("%-#{width}s %s", "#{label}:", value) }.join("\n")}\n"
      end

      def self.state_text(row)
        case row.state
        when "running", "died" then "#{LABELS.fetch(row.state)} (pid #{row.pid})"
        else LABELS.fetch(row.state)
        end
      end

      def self.counts_text(row)
        return "held unknown, remaining unknown" if row.held.nil?

        text = "held #{Eta.commas(row.held)}, remaining #{Eta.commas(row.remaining)}"
        text = "#{text} (as logged)" if row.counts_from == "log"
        backlog = row.unloaded&.render
        backlog = "loaded" if backlog == "all loaded" && row.index_state
        [text, backlog, (index_text(row) if row.index_state)].compact.join(" · ")
      end

      # The slice state when not current: what it means, in words.
      def self.index_text(row)
        case row.index_state
        when "pending" then "index PENDING (a killed or crashed index step)"
        else "index BEHIND (loaded rows not yet indexed)"
        end
      end

      # On a complete crawl an approval in force is budget nothing will
      # use: named as unused, never as time left.
      def self.approval_text(approval, row = nil)
        return "none" if approval.nil?

        if row&.state == "complete" && approval.in_force
          unused = approval.note.to_s[LEFT_NOTE, 1]
          return "#{approval.id}: #{unused ? "#{unused} unused" : 'unused'} (the crawl is complete)"
        end

        "#{approval.id} #{approval.in_force ? 'in force' : 'spent'} (#{approval.note})"
      end

      def self.command_text(row)
        text = if row.stop_command then "stop: #{row.stop_command}"
               elsif row.start_command then "start: #{row.start_command}"
               else "no start: #{row.no_start}"
               end
        text = "#{text} · load: #{row.load_command}" if row.load_command
        row.heal_command ? "#{text} · heal: #{row.heal_command}" : text
      end

      # The reason or last event, after the command: a stop reason once
      # (the SUMMARY / STOP event is that reason), a declared state's own
      # words already in no_start.
      def self.event_text(row)
        event = row.last_event && "last #{stamp(row.last_event_at)}: #{row.last_event}"
        case row.state
        when "stopped"
          ended = row.last_event.to_s.match?(/\A(?:SUMMARY|STOP) /)
          ["stopped: #{row.reason}", (event unless ended)].compact.join(" · ")
        when "died" then [row.reason, event].compact.join(" · ")
        when "never-run" then "never run on this box (no trickle state, no crawl ledger)"
        else event
        end
      end

      def self.lane_text(lane)
        return "no slice recorded" if lane.last_slice_at.nil?

        "last slice #{lane.last_slice_at.utc.iso8601} #{lane.classification.to_s.tr('_', '-')}, " \
          "held #{lane.held}, remaining #{lane.remaining}"
      end

      def self.stamp(time) = time ? time.utc.strftime("%Y-%m-%d %H:%M UTC") : "(undated)"
      private_class_method :state_text, :counts_text, :approval_text, :command_text, :event_text, :lane_text, :stamp,
                           :index_text

      private

      # Registration order; only adapters whose class carries the trickle's
      # seam (an unresolvable adapter class is no paced source).
      def paced_entries
        @registry.each_source.select do |entry|
          entry.adapter_class.method_defined?(:paced_crawls)
        rescue Nabu::ValidationError
          false
        end
      end

      def build_row(entry)
        slug = entry.slug
        paths = Trickle::Paths.for(local_dir: @local_dir, slug: slug)
        lanes = lanes_of(entry)
        pid = Trickle.read_pid(paths.pid)
        running = !pid.nil? && @alive.call(pid)
        summary = Trickle::Control.last_line(paths.log, /SUMMARY/)
        state, reason = state_of(entry, lanes, paths, pid, running, summary)
        event, event_at = last_event(paths, lanes)
        held, remaining, from = counts(lanes, paths, running)
        card = crawl_card(slug, pid)
        unloaded = backlog(slug, held, lanes, paths)
        load = format(LOAD, slug: slug) if unloaded&.positive? && !running
        index = @index_state&.call(slug)
        Row.new(slug: slug, state: state, pid: (pid if %w[running died].include?(state)), reason: reason,
                held: held, remaining: remaining, counts_from: from, lanes: lanes, last_event: event,
                last_event_at: event_at, approval: approval_for(slug), run_card: card&.id,
                log: (paths.log if File.file?(paths.log)), unloaded: unloaded, load_command: load,
                index_state: index, heal_command: (format(HEAL, slug: slug) if index),
                **commands(slug, state, reason, card, lanes))
      end

      # The unloaded backlog (LoadBacklog) from what is already recorded —
      # the trickle log's held counts and the lanes' last slices against
      # the run ledger's last load; nil without a ledger reader, a held
      # count, or a readable ledger.
      def backlog(slug, held, lanes, paths)
        return nil if @last_load.nil? || held.nil?

        last = @last_load.call(slug)
        return nil if last == :unknown

        slices = lanes.map do |lane|
          { "at" => lane.last_slice_at&.utc&.iso8601, "held" => { "after" => lane.held } } if lane.last_slice_at
        end
        marks = LoadBacklog.marks_from_log(paths.log) + LoadBacklog.marks_from_slices(slices)
        # The catalog is asked only when no mark precedes the last load.
        unbounded = !last.nil? && marks.none? { |mark| mark.at <= last }
        loaded = @documents&.call(slug) if unbounded
        LoadBacklog.measure(marks: marks, held: held, last_load_at: last, loaded: loaded)
      end

      def state_of(entry, lanes, paths, pid, running, summary)
        return ["running", nil] if running

        suspension = PacedCrawl.suspension(entry.adapter_class)
        return ["suspended", suspension] if suspension

        parking = PacedCrawl.parking(entry.adapter_class)
        return ["parked", parking] if parking
        return ["complete", nil] if !lanes.empty? && lanes.all? { |lane| cone_done?(lane) }
        return ["died", "pid #{pid} gone without its SUMMARY line"] if pid

        if File.file?(paths.log)
          reason = summary && summary[Trickle::Control::SUMMARY_REASON_RE, 1]
          return ["stopped", reason || Trickle::Control.tail(paths, @alive).sub(Trickle::Control::STAMP_RE, "")]
        end
        return ["idle", nil] if lanes.any?(&:last_slice_at)

        ["never-run", nil]
      end

      # The rail plan's exhaustion rule (PacedCrawl.cone_done?, which
      # RailPlan reads too): the last slice found the cone's end, or left
      # nothing selectable, over a census that held something, and no
      # release has reopened it since — nor is a declared one pending.
      def cone_done?(lane) = lane.done

      # The lanes' last slices, read from the crawl ledgers alone; [] when
      # the adapter cannot build its lanes offline. A declared release not
      # yet run (Engine#pending_releases — a ledger read, no universe)
      # adds the ids it hands back to remaining and keeps the cone open.
      def lanes_of(entry)
        engines = entry.build_adapter.paced_crawls(File.join(@canonical_dir, entry.slug))
        engines.map do |name, engine|
          slice = engine.last_slice
          next Lane.new(name: name.to_s) unless slice.is_a?(Hash)

          held = slice.dig("held", "after")
          before = slice.dig("held", "before")
          pending = engine.pending_releases.values.sum(&:size)
          remaining = slice.dig("remaining", "after")
          Lane.new(name: name.to_s, last_slice_at: time(slice["at"]), classification: slice["classification"],
                   held: held, added: held && before && (held - before), remaining: remaining && (remaining + pending),
                   census: slice["census"], done: pending.zero? && PacedCrawl.cone_done?(slice))
        end
      rescue Nabu::Error, JSON::ParserError
        []
      end

      # [text, time] of the newer of the log's last stamped event and the
      # newest lane slice; [nil, nil] when neither exists.
      def last_event(paths, lanes)
        logged = logged_event(paths)
        sliced = lanes.select(&:last_slice_at).max_by(&:last_slice_at)
        sliced &&= [slice_text(sliced), sliced.last_slice_at]
        [logged, sliced].compact.max_by { |_, at| at || Time.at(0) } || [nil, nil]
      end

      def logged_event(paths)
        return nil unless File.file?(paths.log)

        text = Trickle::Control.tail(paths, @alive)
        stamp = text[Trickle::Control::STAMP_RE]
        [text.sub(Trickle::Control::STAMP_RE, ""), stamp && time(stamp.strip)]
      end

      def slice_text(lane)
        held = lane.added ? "#{format('%+d', lane.added)} held, held #{lane.held}" : "held #{lane.held}"
        "slice #{lane.name}: #{lane.classification}, #{held}"
      end

      # [held, remaining, "ledger" | "log"] or [nil, nil, nil].
      def counts(lanes, paths, running)
        known = !lanes.empty? && lanes.all?(&:held)
        held = known ? lanes.sum(&:held) : nil
        remaining = known ? lanes.sum(&:remaining) : nil
        if running && lanes.size == 1
          logged = newer_logged_counts(paths, lanes.first.last_slice_at)
          return [*logged, "log"] if logged
        end
        known ? [held, remaining, "ledger"] : [nil, nil, nil]
      end

      # A running one-lane crawl's numbers from a log line stamped after
      # its last ledgered slice (a BEAT mid-slice), nil when none is newer.
      def newer_logged_counts(paths, ledgered_at)
        line = Trickle::Control.last_line(paths.log, Trickle::Control::STAMP_RE)
        line = Trickle::Control.last_line(paths.log, LOGGED_RE) unless line&.match?(LOGGED_RE)
        return nil unless line&.match?(Trickle::Control::STAMP_RE)

        at = time(line[Trickle::Control::STAMP_RE].strip)
        return nil if ledgered_at && at && at <= ledgered_at

        match = line.match(LOGGED_RE)
        [Integer(match[1], 10), Integer(match[2], 10)]
      end

      def commands(slug, state, reason, card, lanes)
        case state
        when "running"
          stop = card ? format(STOP, id: card.id) : format(STOP_CARDLESS, slug: slug)
          { start_command: nil, stop_command: stop, no_start: "already running" }
        when "suspended"
          { start_command: nil, stop_command: nil, no_start: PacedCrawl.suspension_note(reason) }
        when "parked"
          { start_command: nil, stop_command: nil, no_start: PacedCrawl.parked_note(reason) }
        when "complete"
          at = lanes.filter_map(&:last_slice_at).max
          { start_command: nil, stop_command: nil,
            no_start: "the crawl ledger marks every lane's cone exhausted (last slice " \
                      "#{at&.utc&.strftime('%Y-%m-%d') || 'undated'}) — nothing left to fetch" }
        else
          { start_command: format(START, slug: slug), stop_command: nil, no_start: nil }
        end
      end

      # The live crawl card of +slug+ (the one whose pid the pidfile names
      # first), nil when none.
      def crawl_card(slug, pid)
        live = run_cards.live.select { |card| card.kind == "crawl" && card.scope == slug }
        live.find { |card| card.pid == pid } || live.first
      end

      def run_cards = @run_cards ||= RunCards.new(dir: RunCards.dir(@local_dir), alive: @alive)

      def approval_for(slug)
        gateway = approvals
        approval = gateway.matching(kind: "crawl", scope: slug).first
        return nil if approval.nil?

        refusal = gateway.refusal(approval)
        left = gateway.remaining(approval).seconds
        note = refusal || (left ? "#{Eta.format_seconds([left, 0].max)} left" : "no hours limit")
        Approval.new(id: approval.id, in_force: refusal.nil?, note: note)
      rescue RunApprovals::Error => e
        Approval.new(id: "unreadable", in_force: false, note: e.message)
      end

      def approvals = @approvals ||= RunApprovals.new(dir: RunApprovals.dir(@local_dir), alive: @alive)

      def time(text)
        text && Time.iso8601(text.to_s).utc
      rescue ArgumentError
        nil
      end
    end
  end
end
