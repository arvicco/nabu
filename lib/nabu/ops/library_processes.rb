# frozen_string_literal: true

require "time"

require_relative "../errors"
require_relative "../shell"

module Nabu
  module Ops
    # THE LOOK FOR OTHER LIBRARY PROCESSES (`nabu runs others`): every
    # process on this box that writes or holds the library — a sync, a
    # rebuild, an index refresh or maintain, an embed, a backup, a lect
    # writer, a lemma or reuse build, a rake builder, a paced crawl, a
    # run-register child — read from ONE `ps` listing, whether or not it
    # was started through the run register (a command typed at the
    # owner's terminal has no run card). Read-only: it signals nothing and
    # writes nothing. Each holder carries its pid, start time, terminal
    # and command line.
    #
    # Left out: readers (search, show, the server, the assistant tools), a
    # --dry-run, a --help, a shell wrapping a command (the command's own
    # process is listed), any other program naming nabu in its arguments
    # (a grep), and the asking process itself.
    module LibraryProcesses
      # One process that writes or holds the library. +started_at+ a Time
      # (nil when ps gave none); +tty+ nil when it runs from no terminal.
      Holder = Data.define(:pid, :started_at, :tty, :command, :what)

      NABU = %r{(?:\A|[\s/])nabu\s+}
      LECT_WRITERS = "apply-rules|infer-dates|stage-dictionaries|materialize|assign|withdraw|dossiers"
      # [what, pattern] — the first that matches names the process.
      WRITERS = [
        ["nabu sync", /#{NABU}(?:sync|ingest)\b/],
        ["nabu rebuild", /#{NABU}rebuild\b/],
        ["nabu index", /#{NABU}index\s+(?:refresh|maintain)\b/],
        ["nabu embed", /#{NABU}embed\b(?!.*--status)/],
        ["nabu backup", /#{NABU}backup\b/],
        ["nabu lect apply-rules", /#{NABU}lect\s+apply-rules\b/],
        ["nabu lect", /#{NABU}lect\s+(?:#{LECT_WRITERS})\b/],
        ["nabu lemma-enrich", /#{NABU}lemma-enrich\b/],
        ["nabu reuse build", /#{NABU}reuse\s+build\b/],
        ["rake builders", %r{(?:\A|[\s/])rake\s+(?:\S+\s+)*builders:}],
        ["a paced crawl", /Nabu::Ops::Trickle\.child_main\b/],
        ["a run-register run", /Nabu::Ops::LongRuns\.(?:load_main|run_main|chain_main)\b/]
      ].freeze
      # Flags that make a writer's command a look, not a write.
      LOOKS = /\s--(?:dry-run|help)\b/
      # The programs whose process IS the command (a shell running one is
      # its wrapper; anything else naming nabu is not the library's).
      PROGRAMS = /\A(?:ruby[\d.]*|nabu|rake|bundle)\z/
      # One `ps -axo pid=,tty=,lstart=,command=` row: lstart is five
      # words (Mon Dec 28 03:53:07 2026) under the C locale.
      ROW = /\A\s*(\d+)\s+(\S+)\s+(\w{3}\s+\w{3}\s+\d+\s+\d\d:\d\d:\d\d\s+\d{4})\s+(.+)\z/

      module_function

      # The holders in +ps_text+, this process (+own_pid+) aside.
      def find(ps_text, own_pid: ::Process.pid)
        ps_text.to_s.each_line.filter_map do |raw|
          match = ROW.match(raw.chomp) or next
          pid = match[1].to_i
          command = match[4].strip
          next if pid == own_pid || !library_program?(command) || command.match?(LOOKS)

          what = WRITERS.find { |_, pattern| command.match?(pattern) }&.first or next
          Holder.new(pid: pid, started_at: started(match[3]), tty: tty(match[2]), command: command, what: what)
        end
      end

      # The box's process listing (macOS and Linux ps; the C locale keeps
      # lstart's words English); "" when ps cannot run.
      def ps_text
        Shell.run("env", "LC_ALL=C", "ps", "-axo", "pid=,tty=,lstart=,command=")
      rescue Shell::Error
        ""
      end

      # One line for +holder+; +card+ the id of the run card naming its
      # pid, when one does.
      def line(holder, card: nil)
        since = holder.started_at ? holder.started_at.utc.strftime("%Y-%m-%d %H:%M UTC") : "an unknown time"
        text = "pid #{holder.pid}  since #{since}  #{holder.tty || 'no terminal'}  #{holder.what} — #{holder.command}"
        card ? "#{text}  (run card #{card})" : text
      end

      def to_json_h(holder, card: nil)
        { "pid" => holder.pid, "started_at" => holder.started_at&.utc&.iso8601, "tty" => holder.tty,
          "what" => holder.what, "command" => holder.command, "run_card" => card }
      end

      def library_program?(command) = File.basename(command.split(/\s+/, 2).first.to_s).match?(PROGRAMS)

      def started(text)
        Time.strptime(text.squeeze(" "), "%a %b %d %H:%M:%S %Y")
      rescue ArgumentError
        nil
      end

      def tty(text) = text.start_with?("?") ? nil : text
    end
  end
end
