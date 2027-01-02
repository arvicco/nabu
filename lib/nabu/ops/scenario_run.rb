# frozen_string_literal: true

require "date"
require "digest"
require "fileutils"
require "rbconfig"
require "shellwords"
require "tmpdir"
require "yaml"
require_relative "../display"
require_relative "../errors"
require_relative "../reader_commands"
require_relative "../saved_set_shelf"
require_relative "../shell"

module Nabu
  module Ops
    # The task-scenario set as a gate instrument (`rake scenarios:run`).
    # A scenario file holds the tasks a reader brings to the library, each
    # with the command(s) that should answer it, the verdict last recorded
    # (`result:`) and — optionally — a machine-checkable `expect:` list
    # written from OUTSIDE the tool (an edition, a standard dictionary, a
    # known citation). This class runs every scenario's commands one at a
    # time through an injected runner, holds the output against the
    # expectations, applies the latency budgets and tallies the verdicts.
    # It never writes the scenario file: an expectation changes only by a
    # person citing an outside source.
    #
    # The `expect:` list — each entry checks one command's output:
    #
    #   command:            1-based index into `commands` (default 1)
    #   must_include:       a string or list; each must appear in the scope
    #   must_include_raw:   a string or list; each must appear in the output
    #                       byte for byte, neither side normalized (a spelling
    #                       stored as the source writes it)
    #   must_not_include:   a string or list; none may appear anywhere
    #   matches:            a regex or list; each must match in the scope
    #   first_line_matches: a regex the first non-blank line must match
    #   first_hits: N       scope = the first N hits (an address line —
    #                       one starting "urn:", or a KWIC line closed by
    #                       its address and [language], as search --tokens
    #                       prints — with the lines under it)
    #   first_entries: N    scope = the first N entries with the lines under
    #                       them; header and overview lines are skipped. An
    #                       entry opens on a line its command's own output
    #                       grammar marks (ENTRY_HEADS): a hit opening with
    #                       its address (search, parallels), a KWIC line
    #                       closed by its address, [language] and any tags
    #                       (concord, search --tokens),
    #                       or a dictionary entry's header (define, show)
    #   first_lines: N      scope = the first N non-blank lines
    #   address:            an address or list; each must open an entry in
    #                       the scope. Matched component by component on the
    #                       ":" splits: the named address's components must
    #                       begin the entry's, each equal or extended by a
    #                       "." part — so urn:cts:greekLit:tlg0527.tlg005:8.3
    #                       names Deuteronomy 8.3 in every edition, and
    #                       urn:nabu:dict:lewis-short any entry of that shelf
    #   column_matches:     a regex that must match at one display column
    #                       shared by every entry line in the scope (the
    #                       keyword column of a concordance); cells counted
    #                       as the terminal draws them (a Han character is 2)
    #   exit: N             the exit status the command must end with
    #   max_seconds: S      this command's own time budget (over = slow)
    #   fails_as:           wrong (default) | missing — what a failure of
    #                       this check means (a capability absent, not a
    #                       wrong answer)
    #   same_files_as:      N, or {command: N, files: GLOB} — the files this
    #                       command wrote (those matching GLOB, default
    #                       every file) are byte for byte the files command
    #                       N wrote, by name and sha256, and there is at
    #                       least one (a seeded export drawn twice)
    #
    # Texts compare in NFC. The verdicts follow the scenario file's own
    # legend: pass | wrong | missing | slow | unverified.
    #
    #   * no command at all                       → missing
    #   * no `expect:`, an unknown expect key, or a
    #     check on a command that was not run      → unverified (never pass)
    #   * a command killed at the timeout          → slow
    #   * a failed check                           → wrong (or missing, by
    #                                                 its fails_as)
    #   * right, but a command over the ceiling or
    #     its max_seconds                          → slow
    #   * right, but a command over its card or
    #     reader budget                            → slow (OVER BUDGET)
    #   * otherwise                                → pass
    #
    # Only read commands run (READ_VERBS: the reader's commands as
    # Nabu::ReaderCommands names them, `index doctor`, `runs list`, `runs
    # roster`, and an export table into the run's scratch directory); a
    # command with another verb or a writing flag (WRITING_FLAG, the
    # reader's own WRITING_FLAGS) is never run. The budgets (every reader
    # command under READER_BUDGET_S, cards under CARD_BUDGET_S, nothing over
    # CEILING_S) list each breach by name, and a right answer over any of
    # them does not pass: it is slow, reported OVER BUDGET.
    #
    # `export` writes files, so it runs only as one of its tables
    # (EXPORT_TABLES) with `--out` appended: a directory of its own under a
    # scratch directory the run creates for each scenario and removes once
    # the scenario is judged. The library is read, never written (every
    # export table opens its databases read-only). A command that names its
    # own output (`--out`) is refused, and so is the passage stream (export
    # passages without --stratum), which writes no file to direct and
    # prints the whole corpus.
    #
    # A command whose program is curl or lsof asks the local front end
    # (`nabu server`) in the loopback-port form only (FRONT_END_URL and the
    # rules beside it; anything else is "not run:"). The run starts ONE
    # server when a selected scenario asks it, fills PORT in, and stops it
    # at the end; a server that does not start makes those commands
    # DID_NOT_START, and a scenario resting on them cannot be asked
    # (missing). A route's budget is its tool's (/api/show → a card).
    class ScenarioRun
      DEFAULT_FILE = File.join(".docs", "surveys", "tooling-scenarios-2026-12.yml")
      VERDICTS = %w[pass wrong missing slow unverified].freeze
      # The report's words for each verdict ("missing" is a capability the
      # library lacks: the task cannot be asked).
      LABELS = { "pass" => "PASS", "wrong" => "WRONG", "missing" => "CANNOT ASK", "slow" => "SLOW",
                 "unverified" => "UNVERIFIED" }.freeze
      CARD_BUDGET_S = 2.0
      READER_BUDGET_S = 3.0
      CEILING_S = 10.0
      # The per-command kill (the review's own ceiling was two minutes).
      TIMEOUT_S = 120
      # The cards: one record looked up, under the card budget. Every one is
      # a reader command (a test holds them to Nabu::ReaderCommands).
      CARD_VERBS = %w[show cite signs lemma char place entity etym define sense].freeze
      # The operator's reads: a whole command (nil) or only the named
      # subcommands. `list` is a reader command but reads the whole shelf,
      # so it keeps the ceiling as its budget.
      OPERATOR_READS = { "status" => nil, "list" => nil, "index" => %w[doctor], "runs" => %w[list roster] }.freeze
      # `formulas` boots the whole library (it shares the batch producer's
      # code), but without --batch, a writing flag, it only reads.
      EXTRA_READER_VERBS = %w[formulas].freeze
      # Every reader command that is neither a card nor an operator's read,
      # derived from the one list bin/nabu boots lean (Nabu::ReaderCommands),
      # so a new reader command (collocates, keywords) runs here without a
      # second list to forget. `links` reads the links journal and the
      # catalog only (its --db names another journal to read).
      READER_VERBS = (ReaderCommands::NAMES - CARD_VERBS - OPERATOR_READS.keys + EXTRA_READER_VERBS).freeze
      # The export tables (Nabu::ExportCLI), each writing <table>.<format>
      # and its manifest into the directory --out names.
      EXPORT_TABLES = %w[documents links lemmas align collation passages].freeze
      READ_VERBS = (CARD_VERBS + READER_VERBS).to_h { |verb| [verb, nil] }
                                              .merge(OPERATOR_READS, "export" => EXPORT_TABLES).freeze
      WRITING_FLAG = /\A--(?:export|out|write)|\A--save(?!=|\z)/
      # A saved result set (search|concord|lemma --save NAME) writes the
      # reader's save area: it runs only while the save gateway points at
      # the scenario's own scratch (#with_save_area), where `rerun` reads it
      # back; the reader's real save area is never written.
      SAVE_FLAG = /\A--save(?:=|\z)/
      EXPECT_KEYS = %w[command must_include must_include_raw must_not_include matches first_line_matches first_hits
                       first_entries
                       first_lines address column_matches exit max_seconds fails_as same_files_as].freeze
      HIT_LINE = /\Aurn:/
      # The local front end (`nabu server`). A command whose program is curl
      # or lsof asks it, and runs only in the loopback-port form: every URL
      # http://127.0.0.1:PORT/…, lsof only as `-nP -iTCP:PORT
      # -sTCP:LISTEN`, curl only with the options below, no shell syntax
      # outside quotes (commands run as argv, never through a shell). PORT
      # is filled in from the server the run starts.
      FRONT_END_PROGRAMS = %w[curl lsof].freeze
      FRONT_END_URL = %r{\Ahttp://127\.0\.0\.1:PORT(?:/[^\s]*)?\z}
      CURL_FLAGS = %w[-s -S -i -f --silent --show-error --include --fail].freeze
      CURL_VALUED = %w[-X -H -d -w --request --header --data --data-raw --write-out].freeze
      LSOF_ARGS = %w[-n -P -nP -Pn -iTCP:PORT -sTCP:LISTEN].freeze
      # Unquoted, these would be shell syntax (pipes, redirection, command
      # substitution, globbing); inside double quotes, $ and ` still are.
      SHELL_SYNTAX = /[|;&<>`$(){}*?\[\]~\n]/
      DID_NOT_START = "not run: the front end did not start"
      SERVER_START_S = 60
      SERVER_LINE = %r{\ANabu Server \S+ — http://127\.0\.0\.1:(\d+)/}
      # The lines that open an entry, by the commands' own output grammar;
      # the capture is the entry's address. A copy listed under a hit
      # ("    = also 1: urn:…"), a resolved citation ("  Il. 5.34 → urn:…")
      # and an overview line open none.
      # A KWIC line (concord, search --tokens) closes on its address and
      # [language], then any tags after them: a lemma row's tier
      # ([silver]), a source's text quality ([transcribed], [raw-ocr];
      # none for edited text) and the sense lane's "  (lemma)".
      KWIC_HEAD = /\s(urn:\S+) \[[^\]\s]+\](?: \[[^\]\s]+\])*(?: {2}\([^()]*\))?\s*\z/
      ENTRY_HEADS = [
        /\A(urn:\S+)/,                                          # search, parallels: the address opens the hit
        KWIC_HEAD,                                              # concord, search --tokens: "urn [lang] [tags]"
        /\A\S.* — .*\](?: \(withdrawn\))? {2}(urn:\S+)\s*\z/ # define, show: "head [lang] — title [licence]  urn"
      ].freeze

      # What one command did: the runner's answer.
      Outcome = Data.define(:output, :status, :seconds, :timed_out)
      # One command of a scenario as run (or not: ran false, with a note).
      Command = Data.define(:index, :text, :ran, :seconds, :chars, :timed_out, :note)
      # One scenario's verdict. +checked+ is false when the verdict is
      # unverified for want of an expectation — such a verdict is never
      # compared with the recorded one.
      # +rewritten+ is the scenario's own `rewritten:` note (free text: a
      # scenario that could not be made to pass, re-written for a like task
      # that can), or nil.
      # +over_budget+ is true when a right answer was slow only by a card
      # or reader budget breached under the ceiling: the verdict is then
      # slow (over budget does not pass) and the reasons are the breaches.
      Verdict = Data.define(:id, :persona, :task, :recorded, :verdict, :reasons, :commands, :checked, :rewritten,
                            :over_budget) do
        def initialize(over_budget: false, **rest) = super
      end

      Report = Data.define(:skipped, :path, :date, :verdicts, :breaches, :ids) do
        def initialize(ids: nil, **rest) = super
        def tally = VERDICTS.to_h { |name| [name, verdicts.count { |each| each.verdict == name }] }
        def failing = verdicts.reject { |each| each.verdict == "pass" }
        def unexpected = verdicts.reject(&:checked)
        def rewritten = verdicts.select(&:rewritten)

        def changed
          verdicts.select { |each| each.checked && each.recorded && each.recorded != each.verdict }
        end

        def regressed = changed.select { |each| each.recorded == "pass" }
      end

      # The live runner: bin/nabu under the current Ruby, from +root+, with
      # the ceiling enforced by Shell.capture_within; seconds are wall-clock.
      def self.cli_runner(root:)
        bin = File.join(root, "bin", "nabu")
        lambda do |argv, timeout:|
          started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
          result = Nabu::Shell.capture_within(RbConfig.ruby, bin, *argv, seconds: timeout, chdir: root)
          Outcome.new(output: result.output, status: result.status, timed_out: result.timed_out,
                      seconds: (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).round(2))
        end
      end

      # The live program runner for front-end commands (curl, lsof): the
      # argv as given, from +root+, under the same ceiling.
      def self.program_runner(root:)
        lambda do |argv, timeout:|
          started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
          result = Nabu::Shell.capture_within(*argv, seconds: timeout, chdir: root)
          Outcome.new(output: result.output, status: result.status, timed_out: result.timed_out,
                      seconds: (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).round(2))
        end
      end

      # The live front end: `bin/nabu server --port 0 --no-browser` from
      # +root+ for the length of the block, which receives the port read
      # from the server's own "Nabu Server <version> — http://127.0.0.1:N/"
      # line, or nil when no such line came within +within+ seconds (or the
      # program could not start). The server is stopped when the block ends.
      def self.front_end(root:, within: SERVER_START_S)
        argv = [RbConfig.ruby, File.join(root, "bin", "nabu"), "server", "--port", "0", "--no-browser"]
        lambda do |&block|
          yielded = false
          Nabu::Shell.background(*argv, chdir: root) do |session|
            port = server_port(session, within: within)
            yielded = true
            block.call(port)
          end
        rescue Nabu::Shell::Error
          raise if yielded

          block.call(nil)
        end
      end

      def self.server_port(session, within:)
        deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + within
        loop do
          left = deadline - Process.clock_gettime(Process::CLOCK_MONOTONIC)
          return nil unless left.positive?

          line = session.read_line(within: left)
          return nil if line.nil?

          port = line[SERVER_LINE, 1]
          return Integer(port) if port
        end
      end
      private_class_method :server_port

      # +runner+: (argv, timeout:) → Outcome, for bin/nabu commands.
      # +program_runner+: the same shape, for front-end commands (argv from
      # the program on). +front_end+: called with a block once per run when
      # a selected scenario asks the front end; yields the port, or nil when
      # the server did not start. Without both, front-end commands are not
      # run. +ids+: the scenario ids to run (strings; nil = all).
      # +progress+: called with one line per scenario as it finishes (a gate
      # run takes minutes).
      def initialize(path:, runner:, program_runner: nil, front_end: nil, ids: nil, today: Date.today,
                     timeout: TIMEOUT_S, progress: nil)
        @path = path
        @runner = runner
        @program_runner = program_runner
        @front_end = front_end
        @ids = ids&.map(&:to_s)
        @today = today
        @timeout = timeout
        @progress = progress
      end

      def run
        return Report.new(skipped: true, path: @path, date: @today, verdicts: [], breaches: []) unless File.file?(@path)

        breaches = []
        list = scenarios
        verdicts = with_front_end(list) do
          list.map do |scenario|
            verdict = judge(scenario, breaches)
            @progress&.call(progress_line(verdict))
            verdict
          end
        end
        Report.new(skipped: false, path: @path, date: @today, verdicts: verdicts, breaches: breaches, ids: @ids)
      end

      # The id list a run names (SCENARIOS_IDS, or the task's arguments):
      # ids separated by commas, spaces, ; or +. Nil when nothing is named
      # (every scenario runs).
      def self.parse_ids(text)
        ids = text.to_s.split(/[\s,;+]+/).reject(&:empty?)
        ids.empty? ? nil : ids
      end

      # A run that selected no scenario (ids that name none, or a file
      # with none) is not a clean run: the plain line the gate stops with.
      def self.nothing_selected(report)
        named = report.ids ? "has the id(s) #{report.ids.join(',')}" : "is listed"
        "scenarios:run — no scenario of #{report.path} #{named}; nothing was run"
      end

      # The gate: a run stops, like the test suite, when any scenario of the
      # run does not pass — wrong, cannot be asked, slow or unverified —
      # whatever verdict the file recorded before. Returns the line the
      # task aborts with, or nil (every scenario run passes, or no file);
      # a run that selected nothing stops too.
      def self.gate_failure(report)
        return nil if report.skipped
        return nothing_selected(report) if report.verdicts.empty?
        return nil if report.failing.empty?

        ids = report.failing.map(&:id)
        "scenarios:run — #{ids.size} scenario(s) do not pass: #{ids.join(', ')}"
      end

      # The printed report: what does not pass first, in plain words, each
      # scenario named with its reasons; then the counts, the re-written
      # scenarios, the budget breaches, and the verdicts that moved from
      # the recorded ones.
      def self.render(report)
        return ["scenarios:run — no scenario file at #{report.path}; skipped"] if report.skipped
        return ["scenarios:run — no scenario selected; the gate stops"] if report.verdicts.empty?

        total = report.verdicts.size
        lines = ["scenarios:run — #{total} scenario(s) from #{report.path} on #{report.date.iso8601}"]
        lines << if report.failing.empty?
                   "every one of the #{total} scenario(s) run passes"
                 else
                   "#{report.failing.size} of #{total} scenario(s) do not pass; the gate stops:"
                 end
        report.failing.each do |each|
          label = each.over_budget ? "OVER BUDGET" : LABELS[each.verdict]
          lines << format("%<verdict>-11s %<id>-4s %<persona>s — %<task>s", verdict: label, id: each.id,
                                                                            persona: each.persona || "-",
                                                                            task: each.task || "-")
          each.reasons.each { |reason| lines << "              #{reason}" }
        end
        lines << "  #{report.tally.map { |name, count| "#{name} #{count}" }.join(' · ')}"
        unless report.rewritten.empty?
          lines << "  #{report.rewritten.size} scenario(s) re-written for a like task: " \
                   "#{report.rewritten.map(&:id).join(', ')}"
        end
        report.breaches.each { |breach| lines << "BUDGET      #{breach}" }
        report.changed.each do |each|
          lines << format("CHANGED     %<id>-4s %<from>s → %<to>s", id: each.id, from: each.recorded, to: each.verdict)
        end
        unless report.unexpected.empty?
          lines << "  #{report.unexpected.size} scenario(s) carry no machine expectation " \
                   "(unverified, not compared): #{report.unexpected.map(&:id).join(', ')}"
        end
        lines
      end

      # The dated result: +out+ a directory → scenario-tally-<date>.yml in
      # it; otherwise the exact path. Returns the path written.
      def self.write_tally(report, out:, gate: nil)
        path = File.directory?(out) ? File.join(out, "scenario-tally-#{report.date.iso8601}.yml") : out
        FileUtils.mkdir_p(File.dirname(path))
        File.write(path, tally_document(report, gate: gate).to_yaml)
        path
      end

      def self.tally_document(report, gate: nil)
        {
          "date" => report.date.iso8601, "gate" => gate, "file" => report.path, "tally" => report.tally,
          "board_row" => board_row(report, gate: gate), "breaches" => report.breaches,
          "not_passing" => report.failing.map(&:id), "rewritten" => report.rewritten.map(&:id),
          "changed" => report.changed.map { |each| { "id" => each.id, "from" => each.recorded, "to" => each.verdict } },
          "scenarios" => report.verdicts.map do |each|
            { "id" => each.id, "verdict" => each.verdict, "recorded" => each.recorded, "reasons" => each.reasons,
              "commands" => each.commands.map do |command|
                { "command" => command.text, "ran" => command.ran, "seconds" => command.seconds,
                  "chars" => command.chars, "timed_out" => command.timed_out, "note" => command.note }
              end }
          end
        }
      end

      # One row for the tooling board's tally table (Date | Gate | Pass |
      # Wrong | Cannot be asked | Slow | Unverified | Named failures).
      def self.board_row(report, gate: nil)
        counts = report.tally
        named = %w[wrong missing slow].filter_map do |name|
          ids = report.verdicts.select { |each| each.verdict == name }.map(&:id)
          "#{name}: #{ids.join(', ')}" unless ids.empty?
        end
        cells = [report.date.iso8601, gate || "-", counts["pass"], counts["wrong"], counts["missing"], counts["slow"],
                 counts["unverified"], named.empty? ? "-" : named.join("; ")]
        "| #{cells.join(' | ')} |"
      end

      private

      def scenarios
        data = YAML.safe_load_file(@path) || {}
        list = data.is_a?(Hash) ? Array(data["scenarios"]) : []
        list = list.select { |scenario| @ids.include?(scenario["id"].to_s) } if @ids
        list
      end

      def judge(scenario, breaches)
        id = scenario["id"].to_s
        texts = Array(scenario["commands"])
        base = { id: id, persona: scenario["persona"], task: scenario["task"], recorded: scenario["result"],
                 rewritten: scenario["rewritten"]&.to_s }
        if texts.empty?
          return Verdict.new(**base, verdict: "missing", reasons: ["no command can ask this"], commands: [],
                                     checked: true)
        end

        # The scenario's scratch (class note): every file an export writes
        # lands under it, and it is gone once the verdict is reached.
        Dir.mktmpdir("nabu-scenario-") do |scratch|
          commands, outcomes = with_save_area(scratch) { run_commands(texts, scratch) }
          mine = commands.filter_map { |command| breach(id, command) }
          breaches.concat(mine)
          verdict, reasons, checked = decide(Array(scenario["expect"]), commands, outcomes)
          # Over a card or reader budget does not pass, though the answer
          # is right: the scenario is slow, its reasons the breaches.
          over = verdict == "pass" && !mine.empty?
          if over
            verdict = "slow"
            reasons = mine.map { |line| line.delete_prefix("#{id} ") }
          end
          Verdict.new(**base, verdict: verdict, reasons: reasons, commands: commands, checked: checked,
                              over_budget: over)
        end
      end

      def run_commands(texts, scratch)
        outcomes = {}
        @written = {}
        commands = texts.each_with_index.map do |text, index|
          argv = Shellwords.split(text.to_s)
          front = front_end_command?(argv)
          refusal = front ? front_end_refusal(text.to_s, argv) : refusal(argv)
          if refusal
            Command.new(index: index + 1, text: text, ran: false, seconds: nil, chars: nil, timed_out: false,
                        note: refusal)
          else
            out = File.join(scratch, "command-#{index + 1}") if argv.first == "export"
            runner, run_argv = if front then [@program_runner, with_port(argv)]
                               elsif out then [@runner, [*argv, "--out", out]]
                               else [@runner, argv]
                               end
            outcome = runner.call(run_argv, timeout: @timeout)
            outcomes[index + 1] = outcome
            @written[index + 1] = written_files(out) if out
            Command.new(index: index + 1, text: text, ran: true, seconds: outcome.seconds,
                        chars: outcome.output.to_s.size, timed_out: outcome.timed_out, note: nil)
          end
        end
        [commands, outcomes]
      end

      # The save gateway pointed at +scratch+/saved-sets for the block
      # (the environment the commands inherit), restored after.
      def with_save_area(scratch)
        env = SavedSetShelf::DIR_ENV
        previous = ENV.fetch(env, nil)
        @save_area = ENV[env] = File.join(scratch, "saved-sets")
        yield
      ensure
        @save_area = nil
        previous ? ENV[env] = previous : ENV.delete(env)
      end

      # { path under +dir+ => sha256 } for every file a command wrote.
      def written_files(dir)
        return {} unless File.directory?(dir)

        Dir.glob("**/*", base: dir).sort.each_with_object({}) do |name, files|
          path = File.join(dir, name)
          files[name] = Digest::SHA256.file(path).hexdigest if File.file?(path)
        end
      end

      # One server for the whole run, and only when a selected scenario
      # asks the front end; @port is its port, or nil when it did not start.
      def with_front_end(list, &)
        @port = nil
        @front_end_up = false
        return yield unless @front_end && @program_runner && list.any? { |scenario| front_end_scenario?(scenario) }

        result = nil
        @front_end.call do |port|
          @port = port
          @front_end_up = true
          result = yield
        end
        result
      end

      def front_end_scenario?(scenario)
        Array(scenario["commands"]).any? { |text| front_end_command?(Shellwords.split(text.to_s)) }
      rescue ArgumentError
        false
      end

      def front_end_command?(argv) = FRONT_END_PROGRAMS.include?(argv.first)

      def front_end_refusal(text, argv)
        program = argv.first
        return "not run: #{program} is asked only in the http://127.0.0.1:PORT form" if shell_syntax?(text)

        refusal = program == "curl" ? curl_refusal(argv.drop(1)) : lsof_refusal(argv.drop(1))
        return refusal if refusal
        return "not run: no front end in this run" unless @front_end_up

        @port ? nil : DID_NOT_START
      end

      # True when +text+ carries shell syntax outside single quotes (a
      # backslash escapes the next character outside quotes).
      def shell_syntax?(text)
        quote = nil
        escaped = false
        text.each_char do |char|
          if escaped then escaped = false
          elsif quote == "'" then quote = nil if char == "'"
          elsif quote == '"'
            return true if ["$", "`"].include?(char)

            quote = nil if char == '"'
          elsif char == "\\" then escaped = true
          elsif ["'", '"'].include?(char) then quote = char
          elsif char.match?(SHELL_SYNTAX) then return true
          end
        end
        false
      end

      def curl_refusal(args)
        urls = 0
        until args.empty?
          arg = args.shift
          if CURL_FLAGS.include?(arg) || arg.match?(/\A-[sSif]+\z/) then next
          elsif CURL_VALUED.include?(arg)
            value = args.shift.to_s
            from_file = arg.start_with?("-d", "--data") && value.start_with?("@")
            return "not run: curl #{arg} #{value} reads a file" if from_file
            return "not run: curl #{arg} names another address" if value.include?("://")
          elsif %w[-o --output].include?(arg)
            value = args.shift
            return "not run: curl #{arg} #{value} writes a file" unless value == File::NULL
          elsif arg.match?(FRONT_END_URL) then urls += 1
          elsif arg.start_with?("-") then return "not run: curl #{arg} is not among the front end's options"
          else return "not run: #{arg} is not an http://127.0.0.1:PORT/ address"
          end
        end
        urls.zero? ? "not run: curl names no http://127.0.0.1:PORT/ address" : nil
      end

      def lsof_refusal(args)
        return "not run: lsof is asked only as -nP -iTCP:PORT -sTCP:LISTEN" unless
          args.include?("-iTCP:PORT") && (args - LSOF_ARGS).empty?

        nil
      end

      # PORT filled in: in the URLs and lsof's -iTCP:PORT, nowhere else.
      def with_port(argv)
        argv.map do |arg|
          arg.match?(FRONT_END_URL) || arg == "-iTCP:PORT" ? arg.sub(":PORT", ":#{@port}") : arg
        end
      end

      def refusal(argv)
        verb, sub = argv
        return "not run: no command" unless verb
        return "not run: #{verb} is not a read command" unless READ_VERBS.key?(verb)

        allowed = READ_VERBS[verb]
        return "not run: #{verb} #{sub} is not a read command" if allowed && !allowed.include?(sub)

        flag = argv.find { |arg| arg.match?(WRITING_FLAG) || arg.match?(ReaderCommands::WRITING_FLAGS) }
        return "not run: #{flag} writes" if flag

        save = argv.find { |arg| arg.match?(SAVE_FLAG) }
        return "not run: #{save} writes outside a scratch save area" if save && !@save_area
        if verb == "export" && sub == "passages" && argv.none? { |arg| arg.start_with?("--stratum") }
          return "not run: the passage stream prints the corpus and writes no file to direct"
        end

        nil
      end

      def decide(checks, commands, outcomes)
        return ["unverified", ["no machine-checkable expectation"], false] if checks.empty?

        unknown = checks.flat_map { |check| check.is_a?(Hash) ? check.keys - EXPECT_KEYS : ["(not a mapping)"] }
        return ["unverified", ["unknown expect key #{unknown.uniq.join(', ')}"], true] unless unknown.empty?

        unrun = checks.flat_map { |check| [Integer(check.fetch("command", 1)), *same_files_command(check)] }
                      .uniq.sort.reject { |n| outcomes.key?(n) }
        unless unrun.empty?
          notes = unrun.map { |n| "command #{n}: #{commands[n - 1]&.note || 'no such command'}" }
          down = unrun.all? { |n| commands[n - 1]&.note == DID_NOT_START }
          return [down ? "missing" : "unverified", notes, true]
        end

        killed = commands.select(&:timed_out)
        unless killed.empty?
          return ["slow", killed.map { |command| "command #{command.index} killed at the #{@timeout} s ceiling" }, true]
        end

        failures = checks.flat_map do |check|
          index = Integer(check.fetch("command", 1))
          (failed(check, outcomes.fetch(index)) + same_files_failures(check, index)).map do |message|
            [check.fetch("fails_as", "wrong"), "command #{index}: #{message}"]
          end
        end
        unless failures.empty?
          verdict = failures.any? { |kind, _| kind != "missing" } ? "wrong" : "missing"
          return [verdict, failures.map(&:last), true]
        end

        slow = slow_reasons(checks, commands, outcomes)
        return ["slow", slow, true] unless slow.empty?

        ["pass", [], true]
      end

      def slow_reasons(checks, commands, outcomes)
        own = checks.select { |check| check["max_seconds"] }.filter_map do |check|
          index = Integer(check.fetch("command", 1))
          seconds = outcomes.fetch(index).seconds
          limit = Float(check["max_seconds"])
          "command #{index} took #{seconds} s, over its #{limit} s budget" if seconds > limit
        end
        over = commands.select { |command| command.ran && command.seconds > CEILING_S }.map do |command|
          "command #{command.index} took #{command.seconds} s, over the #{CEILING_S} s ceiling"
        end
        (own + over).uniq
      end

      def failed(check, outcome)
        output = nfc(outcome.output)
        scope = scope_of(output, check)
        messages = []
        list(check["must_include"]).each do |text|
          messages << "#{text.inspect} not found#{scope_label(check)}" unless scope.include?(nfc(text))
        end
        raw = outcome.output.to_s.dup.force_encoding(Encoding::UTF_8).scrub("�")
        list(check["must_include_raw"]).each do |text|
          messages << "#{text.inspect} not found byte for byte" unless raw.include?(text.to_s)
        end
        list(check["must_not_include"]).each do |text|
          messages << "#{text.inspect} present" if output.include?(nfc(text))
        end
        list(check["matches"]).each do |pattern|
          messages << "#{scope_label(check, lead: 'output')} does not match /#{pattern}/" unless
            Regexp.new(nfc(pattern)).match?(scope)
        end
        if (pattern = check["first_line_matches"])
          first = output.lines.map(&:chomp).find { |line| !line.strip.empty? }.to_s
          messages << "first line #{first[0, 80].inspect} does not match /#{pattern}/" unless
            Regexp.new(nfc(pattern)).match?(first)
        end
        if check.key?("exit") && outcome.status != Integer(check["exit"])
          messages << "exit #{outcome.status}, expected #{check['exit']}"
        end
        messages + entry_failures(check, scope)
      end

      # same_files_as: N or {command: N, files: GLOB} → [N, GLOB].
      def same_files_spec(check)
        value = check["same_files_as"]
        return nil if value.nil?

        value.is_a?(Hash) ? [Integer(value.fetch("command")), value.fetch("files", "*").to_s] : [Integer(value), "*"]
      end

      def same_files_command(check) = same_files_spec(check)&.first

      # The files command +index+ wrote that match the glob, against those
      # of the command named: the same names, the same sha256, at least one.
      def same_files_failures(check, index)
        other, glob = same_files_spec(check)
        return [] unless other

        mine = matching(@written.fetch(index, {}), glob)
        theirs = matching(@written.fetch(other, {}), glob)
        return ["wrote no file matching #{glob}"] if mine.empty?
        return ["wrote #{mine.keys.join(', ')}; command #{other} wrote #{theirs.keys.join(', ')}"] unless
          mine.keys == theirs.keys

        changed = mine.keys.reject { |name| theirs[name] == mine[name] }
        changed.map { |name| "#{name} differs from command #{other}'s" }
      end

      def matching(files, glob) = files.select { |name, _| File.fnmatch?(glob, name, File::FNM_PATHNAME) }

      # The checks that read entries: the addresses opening them, and the
      # shared column of their lines.
      def entry_failures(check, scope)
        messages = []
        addresses = scope.lines.filter_map { |line| entry_address(line.chomp) }
        list(check["address"]).each do |wanted|
          next if addresses.any? { |address| address_match?(nfc(wanted), address) }

          messages << "#{wanted} heads none of #{scope_name(check) || 'the entries'}"
        end
        if (pattern = check["column_matches"])
          heads = scope.lines.map(&:chomp).select { |line| entry_address(line) }
          unless shared_column?(heads, Regexp.new(nfc(pattern)))
            entries = heads.size == 1 ? "1 entry" : "#{heads.size} entries"
            messages << "no column holds /#{pattern}/ on every one of #{entries}"
          end
        end
        messages
      end

      def entry_address(line)
        ENTRY_HEADS.each do |head|
          match = head.match(line)
          return match[1] if match
        end
        nil
      end

      # +wanted+'s ":" components begin +address+'s, each equal or extended
      # by a "." part (tlg0527.tlg005 → tlg0527.tlg005.1st1K-grc1; 8.3 →
      # 8.3 or 8.3.1, never 8.30).
      def address_match?(wanted, address)
        want = wanted.split(":")
        have = address.split(":")
        return false if want.size > have.size

        want.zip(have).all? { |part, held| held == part || held.start_with?("#{part}.") }
      end

      # True when one display column starts a match of +regex+ on every
      # line (and there is at least one line).
      def shared_column?(lines, regex)
        return false if lines.empty?

        columns = lines.map { |line| match_columns(line, regex) }
        !columns.reduce(:&).empty?
      end

      def match_columns(line, regex)
        columns = []
        position = 0
        while (match = regex.match(line, position))
          start = match.begin(0)
          columns << Nabu::Display.width(line[0, start])
          position = start + 1
        end
        columns
      end

      def scope_of(output, check)
        lines = output.lines.map(&:chomp)
        if (hits = check["first_hits"])
          scoped_hits(lines, Integer(hits)) { |line| line.match?(HIT_LINE) || line.match?(KWIC_HEAD) }
        elsif (entries = check["first_entries"])
          scoped_hits(lines, Integer(entries)) { |line| entry_address(line) }
        elsif (count = check["first_lines"])
          lines.reject { |line| line.strip.empty? }.first(Integer(count)).join("\n")
        else
          output
        end
      end

      # The first +limit+ entries, each opened by a line the block names,
      # with the lines under it; nothing before the first.
      def scoped_hits(lines, limit)
        kept = []
        seen = 0
        lines.each do |line|
          if yield(line)
            seen += 1
            break if seen > limit
          end
          kept << line if seen.positive?
        end
        kept.join("\n")
      end

      def scope_name(check)
        if check["first_hits"] then "the first #{check['first_hits']} hit(s)"
        elsif check["first_entries"] then "the first #{check['first_entries']} entr(y/ies)"
        elsif check["first_lines"] then "the first #{check['first_lines']} line(s)"
        end
      end

      def scope_label(check, lead: nil)
        label = scope_name(check)
        return lead ? "#{lead} (#{label})" : " in #{label}" if label

        lead || ""
      end

      def breach(id, command)
        return nil unless command.ran

        verb = budget_verb(Shellwords.split(command.text.to_s))
        budget, kind = if CARD_VERBS.include?(verb) then [CARD_BUDGET_S, "card budget"]
                       elsif READER_VERBS.include?(verb) then [READER_BUDGET_S, "reader budget"]
                       else [CEILING_S, "ceiling"]
                       end
        if command.seconds > CEILING_S
          budget = CEILING_S
          kind = "ceiling"
        end
        return nil unless command.seconds > budget

        limit = kind == "ceiling" ? "the #{budget} s ceiling" : "the #{kind} #{budget} s"
        "#{id} command #{command.index} (#{command.text}) took #{command.seconds} s, over #{limit}"
      end

      # The tool a command asks: bin/nabu's verb, or for the front end the
      # route's own tool (http://127.0.0.1:PORT/api/show → show).
      def budget_verb(argv)
        return argv.first unless front_end_command?(argv)

        argv.filter_map { |arg| arg[%r{\Ahttp://127\.0\.0\.1:PORT/api/([\w-]+)}, 1] }.first
      end

      def progress_line(verdict)
        seconds = verdict.commands.filter_map(&:seconds).sum.round(1)
        format("  %<id>-4s %<verdict>-10s %<seconds>6.1f s  %<task>s",
               id: verdict.id, verdict: verdict.verdict, seconds: seconds, task: verdict.task.to_s[0, 60])
      end

      def list(value) = Array(value).map(&:to_s)

      def nfc(text) = text.to_s.dup.force_encoding(Encoding::UTF_8).scrub("�").unicode_normalize(:nfc)
    end
  end
end
