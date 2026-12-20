# frozen_string_literal: true

require_relative "../eta"

module Nabu
  module Ops
    class RunRoster
      # The roster at a glance (`bin/nabu runs roster`, `rake
      # trickle:status`): the summary line, a header, then ONE row per
      # declared crawl in fixed columns — the house style of `nabu status`
      # (computed column widths, numbers right-aligned) — each row cut to
      # the terminal width. Built from the roster's Row values alone: no
      # query of its own. The two-line form with commands and reasons stays
      # behind `--detail` (RunRoster.render) and `runs roster SLUG`.
      #
      #   state       the roster's state word, with FAILED_MARK when the
      #               last load or slice failed (a load that exited non-zero
      #               or died, a crash trace, an index slice left pending, a
      #               fatal stop, an outage abort)
      #   held, remaining  the crawl ledger's counts ("?" unknown)
      #   unloaded    the unloaded backlog ("≤N" an upper bound, "0" all
      #               loaded, "—" unmeasured)
      #   approval    time left on an approval in force, "spent", or "none";
      #               "—" on a complete crawl (its approval's unused budget
      #               is no clock — nothing is pending)
      #   last event  the event's date and one word (event_word); "held",
      #               with FAILED_MARK, for a load whose sync held its
      #               whole-index pass (the command that runs it in the note)
      module Table
        FAILED_MARK = "!"
        GAP = "  "
        INDENT = "  "
        ELLIPSIS = "…"
        DEFAULT_WIDTH = 100
        # Display order: live first, then ended, then never run, then the
        # ones no start applies to (suspended before complete); by name.
        ORDER = { "running" => 0, "stopped" => 1, "died" => 1, "idle" => 2, "never-run" => 2, "suspended" => 3,
                  "parked" => 3, "complete" => 4 }.freeze
        HEADERS = ["source", "state", "held", "remaining", "unloaded", "approval", "last event"].freeze
        RIGHT = [false, false, true, true, true, false, false].freeze
        APPROVAL_MAX = 16
        FAILED_RE = Regexp.union(/load finished, exit [1-9]/, /load reads died/, /crash trace follows/, /left pending/,
                                 /fatal/, /\bfailed\b/, /outage[-_]abort/)
        SLICE_RE = /\A(?:SLICE \S+ #\d+ \[([\w-]+)\]|slice [^:]+: (\w+))/
        # A load that held its whole-index pass (LongRuns::LoadRun's result
        # note): the load is in, the slice pending until the named command.
        INDEX_HELD_RE = /index step HELD/

        module_function

        # The table as the terminal reads it: +width+ the columns each row
        # is cut to.
        def render(rows, width: DEFAULT_WIDTH)
          cells = sort(rows).map { |row| cells_of(row) }
          widths = HEADERS.each_index.map { |i| ([HEADERS] + cells).map { |each| each[i].length }.max }
          lines = [RunRoster.summary_line(rows), line(HEADERS, widths)] + cells.map { |each| line(each, widths) }
          lines = lines.map { |text| cut(text, width) }
          notes = []
          notes << "#{FAILED_MARK} the last load or slice failed" if rows.any? { |row| failed?(row) && !held?(row) }
          if rows.any? { |row| held?(row) }
            notes << "#{FAILED_MARK} held: the load is in, its whole-index pass was not started — " \
                     "bin/nabu index refresh SLUG runs it"
          end
          notes << "detail: bin/nabu runs roster --detail (commands and reasons) · bin/nabu runs roster SLUG"
          "#{(lines + notes.map { |text| cut(text, width) }).join("\n")}\n"
        end

        # The terminal's width when +io+ is one, else DEFAULT_WIDTH.
        def width(io: $stdout)
          return DEFAULT_WIDTH unless io.respond_to?(:tty?) && io.tty?

          cols = io.respond_to?(:winsize) ? io.winsize.last.to_i : 0
          cols.positive? ? cols : DEFAULT_WIDTH
        rescue SystemCallError, IOError
          DEFAULT_WIDTH
        end

        def sort(rows) = rows.sort_by { |row| [ORDER.fetch(row.state, 2), row.slug] }

        def cells_of(row)
          state = RunRoster::LABELS.fetch(row.state, row.state)
          state = "#{state} #{FAILED_MARK}" if failed?(row)
          [row.slug, state, number(row.held), number(row.remaining), unloaded(row),
           row.state == "complete" ? "—" : approval(row.approval), event(row)]
        end

        def line(cells, widths)
          text = cells.each_with_index.map do |cell, i|
            RIGHT[i] ? cell.rjust(widths[i]) : cell.ljust(widths[i])
          end
          "#{INDENT}#{text.join(GAP)}".rstrip
        end

        def cut(text, width)
          return text if text.length <= width

          "#{text[0, [width - ELLIPSIS.length, 0].max]}#{ELLIPSIS}"
        end

        def number(count) = count.nil? ? "?" : Eta.commas(count)

        def unloaded(row)
          measure = row.unloaded
          return "—" if measure.nil?
          return "0" unless measure.positive?

          "#{'≤' unless measure.exact}#{Eta.commas(measure.unloaded)}"
        end

        def approval(approval)
          return "none" if approval.nil?
          return "spent" unless approval.in_force

          note = approval.note.to_s
          note.length > APPROVAL_MAX ? "#{note[0, APPROVAL_MAX - 1]}#{ELLIPSIS}" : note
        end

        def event(row)
          return "—" if row.last_event.nil?

          date = row.last_event_at ? row.last_event_at.utc.strftime("%Y-%m-%d") : "(undated)"
          "#{date} #{event_word(row.last_event)}"
        end

        # The last event in one word: what a slice found (yield,
        # zero-yield, exhausted), what a load did (loaded, failed,
        # loading), why a run ended (stopped, exhausted, zero-yield), or
        # the event's own keyword.
        def event_word(text)
          # held first: its note names the pending slice, which FAILED_RE
          # would read as a failure — and a held load exited 0.
          return "held" if text.match?(INDEX_HELD_RE)
          return "failed" if text.match?(FAILED_RE)

          slice = text.match(SLICE_RE)
          return slice_word((slice[1] || slice[2]).tr("_", "-")) if slice

          case text
          when /load finished, exit 0|\ARESUME / then "loaded"
          when /load reads (?:running|stopping)/ then "loading"
          when /load reads queued|\AQUEUED / then "queued"
          when /cone end|exhausted/ then "exhausted"
          when /zero-yield/ then "zero-yield"
          when /\A(?:SUMMARY|STOP) / then "stopped"
          else text[/\A[A-Z][A-Z-]*/]&.downcase || "event"
          end
        end

        def slice_word(label)
          case label
          when "yield" then "yield"
          when "cone-exhausted" then "exhausted"
          when "clean-stop" then "stopped"
          when "upstream-refusing" then "blocked"
          else "zero-yield"
          end
        end

        def failed?(row) = row.index_state == "pending" || row.last_event.to_s.match?(FAILED_RE) || held?(row)

        def held?(row) = row.last_event.to_s.match?(INDEX_HELD_RE)
      end
    end
  end
end
