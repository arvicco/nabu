# frozen_string_literal: true

require "open3"
require "fileutils"
require_relative "../errors"
require_relative "machine_traces"

module Nabu
  module Ops
    # The local git hook pack (`rake tools:hooks`): three disciplines that
    # were prose-only — and re-offended — compiled into the commit path.
    #
    #   pre-commit  (a) conflict markers in STAGED content (the three
    #                   marker strings, line-anchored — a lone `=======`
    #                   survives a sweep that only looks for `<<<<<<<`);
    #               (b) the mid-rebuild hold: a commit touching a file the
    #                   run reads at STAMP time (the fingerprint's own
    #                   stamp_time_paths: migrations, fold modules, config
    #                   data, builder and index code) while a `nabu rebuild`
    #                   runs FROM THIS CHECKOUT is refused — the stamp would
    #                   name bytes the run never read;
    #               (d) the committer-timezone guard: a non-UTC offset
    #                   stamps the committer's timezone into public history
    #                   (owner rule 2026-11-03) — refused with the TZ=UTC
    #                   fix line;
    #               (f) traces of the machine: an added line carrying this
    #                   machine's home directory, account name as a path
    #                   segment, host name or private address
    #                   (MachineTraces), and any staged path under db/
    #                   outside the migration folders — derived data, never
    #                   tracked. Each refusal names file and line.
    #   pre-push    (g) every commit being pushed carries +0000 on both
    #                   its author and committer dates (a cherry-pick,
    #                   rebase or merge conclusion runs no commit hook) —
    #                   refused with the one rebase that mends the range;
    #   commit-msg  (c) AI-attribution footers, internal workflow ids,
    #                   time-of-day narrative, traces of the machine and
    #                   local-offset timestamps in the message (the
    #                   public-surface hygiene rule's commit half — the
    #                   suite can only guard the tree).
    #
    # Each refusal prints WHY and the override (git's own --no-verify).
    # The scripts live tracked under script/git-hooks/; the installer
    # SYMLINKS them into the hooks dir, so an edit to the tracked script
    # is live at once. Linked worktrees share the main checkout's hooks
    # dir, so the links always target the MAIN checkout's scripts — a
    # worktree's copy would dangle when the worktree is removed.
    #
    # Lives in lib/nabu/ops/ (outside the derivation fingerprint's shared
    # core), loads nothing but the stdlib, and keeps to syntax any Ruby a
    # git client might launch can parse: a hook runs on every commit and
    # must cost well under a second.
    module GitHooks
      # pre-merge-commit runs the pre-commit checks on merge commits —
      # git does NOT fire pre-commit for a `git merge`, so without it a
      # merge bypasses the marker scan, the rebuild hold and the
      # timezone guard (caught live on the first post-guard lane pick).
      HOOKS = %w[pre-commit pre-merge-commit commit-msg pre-push].freeze
      SCRIPT_DIR = File.join("script", "git-hooks")

      OVERRIDE = "override deliberately: git commit --no-verify"

      # Upstream fixture bytes are kept verbatim — a marker-shaped line in
      # them is upstream's, never ours (the suite's sweep uses the same
      # exemption).
      MARKER_EXEMPT = %r{\A(?:test/fixtures/|local/)}
      MARKER_LINE = /\A(?:<{7}(?:\s|\z)|={7}\s*\z|>{7}(?:\s|\z))/

      # What a live rebuild holds: the files it reads at STAMP time, read
      # from the checkout's own DerivationFingerprint.stamp_time_paths (one
      # source of truth — the code identity of every source is pinned at
      # run start, so the shared core and the adapters are not among them).
      # When the fingerprint cannot be read, every lib/nabu and db/migrate
      # path holds (this broad fallback).
      FALLBACK_HOLD = %r{\A(?:lib/nabu/|db/migrate/)}

      # A running full or incremental rebuild, matched on the PROCESS: the
      # command's words up to `nabu rebuild` are an interpreter and its
      # options (ruby, bundle exec, env settings), so a commit or a shell
      # whose arguments merely name the command is none. A dry run reads only.
      LAUNCHER = %r{\A(?:(?:.*/)?(?:ruby[\d.]*|bundle|env)|exec|-\S*|\w+=\S*)\z}
      DRY_RUN = /--dry-run\b/

      # [pattern, reason]. Attribution: the project's commits carry no AI
      # attribution of any kind (trailer, footer, product or session link).
      ATTRIBUTION = [
        [/^\s*co-authored-by:.*\b(?:claude|anthropic)\b/i, "an AI co-author trailer"],
        [/generated\s+(?:with|by)\s+\[?claude/i, "a generated-with-Claude footer"],
        [%r{claude\.(?:ai|com)/}i, "a Claude product or session link"],
        [/noreply@anthropic\.com/i, "an Anthropic attribution address"],
        [/\u{1F916}/, "the robot-emoji attribution footer"]
      ].freeze

      # The numero sign, built from its codepoint: a literal one would trip
      # the tracked-file hygiene guard this list mirrors.
      NUMERO = 0x2116.chr(Encoding::UTF_8)

      # A word fragment, so this file never matches its own temporal
      # patterns (the NUMERO trick again).
      NIGHT = "night"

      # Time-of-day narrative reveals the clock behind the work (owner
      # rule 2026-11-03, minted on a live news-page leak): public text —
      # commit messages included — carries DATES, never day-parts. The
      # tracked-file half lives in test/public_hygiene_test.rb; the
      # commit-timestamp half is the pre-commit timezone guard below.
      TEMPORAL = [
        [Regexp.new("\\bover#{NIGHT}\\b", Regexp::IGNORECASE),
         "time-of-day narrative (dates are the finest public grain)"],
        [Regexp.new("\\b(?:this|same|that|by|one|a single) (?:morning|evening|afternoon|#{NIGHT})\\b",
                    Regexp::IGNORECASE),
         "time-of-day narrative (dates are the finest public grain)"],
        [Regexp.new("\\bto#{NIGHT}\\b|\\blast #{NIGHT}\\b", Regexp::IGNORECASE),
         "time-of-day narrative (dates are the finest public grain)"]
      ].freeze

      # Internal workflow ids and correspondence machinery — the same
      # classes test/public_hygiene_test.rb forbids in tracked files,
      # written so this file never matches its own patterns.
      WORKFLOW_IDS = [
        [Regexp.new(NUMERO), "the numero sign only ever marks an internal register/thread id"],
        # A Q-token in an explicit wikidata context is an identifier
        # (short QIDs share the queue-id shape), never workflow state.
        [/(?<!wikidata:)(?<!wikidata )\bQ\d{2,3}\b/, "an internal work-queue id"],
        [/\bT-\d+\b/, "an internal thread id"],
        [/OWNER\s+ACTIONS/, "an owner-action list"],
        [/email.register|external.communications\.md/, "a private correspondence path"],
        [/\b(?:your|the)\s+Drafts\b|Drafts\s+folder|thank-you\s+draft|mailbox\s+draft/i,
         "correspondence workflow state"]
      ].freeze

      SCISSORS = /^# -+ >8 -+$/

      # The only tracked folders under db/: the numbered migrations of each
      # database (db/migrate, db/<name>_migrate). Everything else there is
      # derived data — .gitignore keeps it out, this check refuses a
      # forced add.
      MIGRATION_DIRS = %r{\Adb/(?:migrate|[a-z]+_migrate)/}

      module_function

      # -- the checks (pure; the hooks feed them git/ps output) ---------------

      # Walk a `git diff --cached -U0` post-image: yields every added line
      # as (path, line_no, text). Staged diffs can carry non-UTF-8 fixture
      # bytes (Windows-1252 upstream files); the patterns the callers scan
      # for are pure ASCII, so scrubbing loses nothing and the walk must
      # never crash a commit.
      def each_added_line(diff)
        path = nil
        line_no = 0
        diff = diff.dup.force_encoding(Encoding::UTF_8).scrub("�")
        diff.each_line do |raw|
          line = raw.chomp
          if line.start_with?("+++ ")
            # --diff-filter=ACMR: every post-image is a real b/ path.
            path = line[4..].sub(%r{\Ab/}, "")
          elsif (hunk = line.match(/\A@@ -\S+ \+(\d+)/))
            line_no = hunk[1].to_i
          elsif line.start_with?("+") && path
            yield path, line_no, line[1..]
            line_no += 1
          end
        end
      end

      # Added lines carrying a conflict marker, from `git diff --cached -U0`
      # output: ["path:line: marker", ...].
      def conflict_markers(diff)
        offenses = []
        each_added_line(diff) do |path, line_no, added|
          if !path.match?(MARKER_EXEMPT) && added.match?(MARKER_LINE)
            offenses << "#{path}:#{line_no}: #{added.strip[0, 40]}"
          end
        end
        offenses
      end

      # Added lines carrying a trace of this machine (+patterns+ from
      # MachineTraces.patterns): ["path:line: reason", ...]. The value
      # itself is never echoed.
      def machine_trace_offenses(diff, patterns:)
        return [] if patterns.empty?

        offenses = []
        each_added_line(diff) do |path, line_no, added|
          patterns.each do |pattern, reason|
            offenses << "#{path}:#{line_no}: #{reason}" if added.match?(pattern)
          end
        end
        offenses
      end

      # Staged (added or modified) paths under db/ outside the migration
      # folders.
      def derived_db_paths(paths)
        paths.select { |path| path.start_with?("db/") && !path.match?(MIGRATION_DIRS) }
      end

      def local_machine_patterns
        MachineTraces.patterns(**MachineTraces.local)
      end

      # -- exit-code discipline ----------------------------------------------
      #
      # Shell outcomes are never neutral (the 2026-11-12 incident family: a
      # chained run's failure sat invisible behind a swallowed pipe exit and
      # a neutral "exit=N" log line, and a dormant launcher bug hid behind
      # the same neutrality for weeks). Three line classes are refused in
      # staged SHELL content — .sh/.bash files, workflow YAML (its run:
      # blocks are shell), and extensionless script/ files whose shebang is
      # a shell:
      #   1. `|| true` with no same-line comment naming why the failure is
      #      ignorable;
      #   2. a gate piped into tail/head and then `&&`-chained — the pipe
      #      exits as the filter, so the chain proceeds over a red gate
      #      (grep conditionals are idiomatic and stay allowed);
      #   3. an echo of a captured exit code (`exit=$…`) with no verdict
      #      word — "ok" or "FAILED" — on the line: a neutral exit=N reads
      #      the same for both outcomes.

      SHELL_FILE = %r{\.(?:sh|bash)\z|\A\.github/workflows/[^/]+\.ya?ml\z}
      SCRIPT_FILE = %r{\Ascript/[^/]+\z}
      SHELL_SHEBANG = /\A#!\s*\S*\b(?:ba|z)?sh\b/

      # ["path:line: reason — excerpt", ...] over the staged diff's shell
      # content. +shebang_of+ answers an extensionless script/ path's first
      # line (nil when unreadable — then it is not treated as shell).
      def exit_code_offenses(diff, shebang_of:)
        offenses = []
        shell = {}
        each_added_line(diff) do |path, line_no, text|
          next unless shell.fetch(path) { shell[path] = shell_path?(path, shebang_of) }

          reason = shell_exit_code_offense(text)
          offenses << "#{path}:#{line_no}: #{reason} — #{text.strip[0, 60]}" if reason
        end
        offenses
      end

      def shell_path?(path, shebang_of)
        return false if path.match?(MARKER_EXEMPT)
        return true if path.match?(SHELL_FILE)
        return false unless path.match?(SCRIPT_FILE)

        shebang_of.call(path).to_s.match?(SHELL_SHEBANG)
      end

      # The reason one shell line offends, or nil. Comment-only lines carry
      # no live pipeline; a trailing comment is read as the justification.
      def shell_exit_code_offense(line)
        code = line.sub(/\A\s*#.*/, "")
        return nil if code.strip.empty?

        if code.match?(/\|\|\s*true\b/) && !code.match?(/\|\|\s*true\b[^#]*#/)
          "a swallowed failure states its reason in a same-line comment"
        elsif code.match?(/\|\s*(?:tail|head)\b[^|&]*&&/)
          "the pipe's exit is the filter's — never chain past a piped gate"
        elsif code.match?(/echo\b[^#]*exit=\$/) && !code.match?(/\b(?:ok|FAILED)\b/)
          "a neutral exit=N reads the same for both outcomes — state the verdict as a word"
        end
      end

      # Live rebuild processes from `ps -Ao pid=,command=` output:
      # [[pid, command], ...]. Dry runs and this probe itself excluded.
      def rebuild_processes(ps_output)
        rows = ps_output.each_line.map do |line|
          pid, command = line.strip.split(/\s+/, 2)
          next unless command && pid.to_i.positive?
          next unless rebuild_command?(command) && !command.match?(DRY_RUN)
          next if pid.to_i == Process.pid

          [pid.to_i, command]
        end
        rows.compact
      end

      # The hold verdict: nil (commit freely) or the refusal text. +cwd_of+
      # maps a pid to its working directory (nil = unknowable, which holds
      # conservatively); a rebuild running from ANOTHER checkout (the main
      # tree, while this commit lands in a lane worktree) cannot be staled
      # by bytes it never reads.
      def rebuild_hold(staged:, processes:, toplevel:, cwd_of:, hold_paths: -> { stamp_time_paths(toplevel) })
        holders = processes.select do |pid, _command|
          cwd = cwd_of.call(pid)
          cwd.nil? || same_tree?(cwd, toplevel)
        end
        return nil if holders.empty?

        core = held(staged, hold_paths.call)
        return nil if core.empty?

        pid, command = holders.first
        shown = core.first(5)
        shown << "+#{core.size - 5} more" if core.size > 5
        <<~MSG
          pre-commit: HOLD — a rebuild is running from this checkout (pid #{pid}: #{command[0, 80]}).
            Staged paths the run reads at stamp time: #{shown.join(', ')}
            Why: the rebuild reads these when it stamps, hours after it loaded its
            code — a commit now makes a stamp name bytes the run never read.
            Leave the work staged; commit once pid #{pid} exits.
            #{OVERRIDE}
        MSG
      end

      # Is +command+ `nabu rebuild`, launched directly or through its
      # interpreter? (Words before it: LAUNCHER only.)
      def rebuild_command?(command)
        words = command.split
        at = words.each_index.find { |index| File.basename(words[index]) == "nabu" && words[index + 1] == "rebuild" }
        !at.nil? && words.first(at).all? { |word| word.match?(LAUNCHER) }
      end

      # The staged paths a rebuild holds: those +paths+ (repo-relative;
      # a trailing "/" a directory) names, or FALLBACK_HOLD's when nil.
      def held(staged, paths)
        return staged.grep(FALLBACK_HOLD) if paths.nil?

        staged.select { |path| paths.any? { |hold| hold.end_with?("/") ? path.start_with?(hold) : path == hold } }
      end

      # The checkout's own stamp-time list (DerivationFingerprint), or nil
      # when it cannot be read. Loaded only while a rebuild runs.
      def stamp_time_paths(toplevel)
        lib = File.join(toplevel, "lib", "nabu")
        require File.join(lib, "errors")
        require File.join(lib, "derivation_fingerprint")
        Nabu::DerivationFingerprint.stamp_time_paths
      rescue LoadError, NameError, SystemCallError
        nil
      end

      def same_tree?(cwd, toplevel)
        real_cwd = File.realpath(cwd)
        real_top = File.realpath(toplevel)
        real_cwd == real_top || real_cwd.start_with?("#{real_top}/")
      rescue SystemCallError
        true
      end

      # Offending lines of a commit message: ["reason: line", ...]. Comment
      # lines and everything below the scissors line are git's, not the
      # message's.
      # +machine+ is this machine's trace patterns (MachineTraces): those
      # name the offending line by number, never echoing the value.
      def message_offenses(message, machine: local_machine_patterns)
        body = message.split(SCISSORS, 2).first.to_s
        lines = body.each_line.map(&:chomp).reject { |line| line.start_with?("#") }
        offenses = (ATTRIBUTION + WORKFLOW_IDS + TEMPORAL).each_with_object([]) do |(pattern, reason), found|
          hit = lines.find { |line| line.match?(pattern) }
          found << "#{reason}: #{hit.strip[0, 72]}" if hit
        end
        traces = machine + [[MachineTraces::LOCAL_TIMESTAMP, "a timestamp with a local time-zone offset"]]
        numbered = body.each_line.with_index(1).reject { |line, _| line.start_with?("#") }
        traces.each do |pattern, reason|
          hit = numbered.find { |line, _| line.match?(pattern) }
          offenses << "#{reason}: message line #{hit.last}" if hit
        end
        offenses
      end

      # Commit timestamps are public history: a non-zero offset stamps
      # the committer's timezone — and with it the working clock — onto
      # every commit forever (owner rule 2026-11-03). House commits
      # stamp UTC; the fix is one env var, printed runbook-style.
      def timezone_offense(utc_offset)
        return nil if utc_offset.zero?

        sign = utc_offset.negative? ? "-" : "+"
        hhmm = format("%<h>02d%<m>02d", h: utc_offset.abs / 3600, m: (utc_offset.abs % 3600) / 60)
        <<~MSG
          pre-commit: REFUSED — this commit would stamp the local timezone (#{sign}#{hhmm}) into public history.
            Why: commit timestamps are public; the offset names the committer's timezone
            and the hour maps the working day. House commits stamp UTC.
            Fix: TZ=UTC git commit …   (or `export TZ=UTC` for the session).
            #{OVERRIDE}
        MSG
      end

      # -- (g) the push guard ---------------------------------------------------
      #
      # A cherry-pick, a rebase or a merge concluded by git itself stamps the
      # committer date in the local zone, and no commit hook runs on it: the
      # pre-commit timezone guard never sees those commits. The push is the
      # last gate before public history, so pre-push reads both dates of
      # every commit being pushed and refuses any offset but +0000.

      ZERO_SHA = /\A0+\z/
      PUSH_OVERRIDE = "override deliberately: git push --no-verify"
      # Author dates survive a plain rebase with their offset; the exec
      # step re-stamps each rewritten commit's author instant at +0000.
      AMEND_UTC = 'git commit -q --amend --no-edit --date="$(git log -1 --format=%at) +0000"'

      PushedCommit = Data.define(:sha, :author_offset, :committer_offset, :parents) do
        def merge? = parents > 1
      end

      # The git rev-list arguments naming the commits each pushed ref adds,
      # from pre-push's stdin ("<local ref> <local sha> <remote ref> <remote
      # sha>" per line). A deletion pushes nothing; a new branch, or a
      # remote tip this clone does not hold, is bounded by everything the
      # remote's tracking refs already carry. +known+ answers whether a sha
      # exists locally.
      def push_ranges(stdin, remote:, known:)
        stdin.each_line.filter_map do |line|
          _local_ref, local_sha, _remote_ref, remote_sha = line.split
          next if local_sha.nil? || local_sha.match?(ZERO_SHA)

          if remote_sha.nil? || remote_sha.match?(ZERO_SHA) || !known.call(remote_sha)
            [local_sha, "--not", "--remotes=#{remote}"]
          else
            ["#{remote_sha}..#{local_sha}"]
          end
        end
      end

      # Commits whose author or committer offset is not +0000, from
      # `git log --format='%H %ad %cd <parent count>' --date=raw` lines
      # (newest first, as git log prints them).
      def push_offenders(log)
        log.each_line.filter_map do |line|
          sha, _at, author, _ct, committer, parents = line.split
          next unless sha && committer
          next if author == "+0000" && committer == "+0000"

          PushedCommit.new(sha: sha, author_offset: author, committer_offset: committer, parents: parents.to_i)
        end
      end

      # The refusal text with the one command that mends the range: a UTC
      # rebase from the oldest offender's parent (or the root) that keeps
      # every author instant and re-stamps both zones as +0000. +root+
      # answers whether a sha has no parent.
      def push_refusal(offenders, root:)
        oldest = offenders.last.sha
        base = root.call(oldest) ? "--root" : "#{oldest}^"
        lines = ["pre-push: REFUSED — #{offenders.size} commit(s) being pushed carry a local time-zone offset:"]
        offenders.first(20).each do |commit|
          zones = []
          zones << "author #{commit.author_offset}" unless commit.author_offset == "+0000"
          zones << "committer #{commit.committer_offset}" unless commit.committer_offset == "+0000"
          lines << "  #{commit.sha[0, 12]} #{zones.join(', ')}"
        end
        lines << "  +#{offenders.size - 20} more" if offenders.size > 20
        lines << "  Why: commit dates are public history; a cherry-pick, rebase or merge stamps"
        lines << "  the local zone and no commit hook runs on it. Mend the range in one command"
        lines << "  (keeps every author instant, re-stamps both dates at +0000), then push again:"
        lines << "    TZ=UTC git rebase --no-ff --rebase-merges --exec '#{AMEND_UTC}' #{base}"
        lines << "  #{PUSH_OVERRIDE}"
        lines.join("\n")
      end

      def pre_push(remote, stdin, err: $stderr, git: method(:git))
        known = lambda do |sha|
          git.call("rev-parse", "--verify", "--quiet", "#{sha}^{commit}")
          true
        rescue RuntimeError
          false
        end
        offenders = push_ranges(stdin, remote: remote, known: known).flat_map do |range|
          push_offenders(git.call("log", "--format=%H %ad %cd %p", "--date=raw", *range).then do |log|
            log.each_line.map { |line| count_parents(line) }.join
          end)
        end
        return 0 if offenders.empty?

        offenders = offenders.uniq(&:sha)
        err.puts push_refusal(offenders, root: lambda { |sha|
          git.call("rev-list", "--parents", "-n", "1", sha).split.size == 1
        })
        1
      end

      # "%H %ad %cd %p" with raw dates → the same line with the parent
      # list replaced by its count.
      def count_parents(line)
        fields = line.split
        "#{(fields[0, 5] + [fields.size - 5]).join(' ')}\n"
      end

      # -- the hook entry points (exit codes) ---------------------------------

      # The author-identity allowlist (the hygiene family's email half,
      # 2026-11-13): commits are public and their author field is scraped —
      # an MCP-directory promoter reached the owner's private address
      # harvested from this repo's history. Only the project's public
      # identities may author a commit; the allowlist names DOMAINS so no
      # private address ever appears in this tracked file.
      PUBLIC_AUTHOR_EMAIL = MachineTraces::PUBLIC_EMAIL

      def author_email_offense(email)
        return nil if email.to_s.match?(PUBLIC_AUTHOR_EMAIL)

        <<~MSG
          pre-commit: REFUSED — this commit would stamp a private address (#{email}) into public history.
            Why: author emails are public and scraped; house commits carry only the
            public identities (the GitHub noreply address, users.noreply.github.com).
            Fix: git config user.email "<id>+<login>@users.noreply.github.com"
            #{OVERRIDE}
        MSG
      end

      # The refusal text for traces of the machine in the staged diff, or
      # for derived db/ paths staged — nil when clean (check (f)).
      def machine_refusal(diff, staged_paths, machine:)
        traces = machine_trace_offenses(diff, patterns: machine)
        derived = derived_db_paths(staged_paths)
        return nil if traces.empty? && derived.empty?

        lines = ["pre-commit: REFUSED — staged content carries this machine or derived data:"]
        lines.concat(traces.first(20).map { |offense| "  #{offense}" })
        lines.concat(derived.first(20).map { |path| "  #{path}: derived data under db/ (not a migration folder)" })
        lines << "  Why: tracked files are public; a local path, account or host name names the"
        lines << "  machine, and db/ outside its migration folders is derived data (.gitignore)."
        lines << "  Use a placeholder (/path/to/nabu) or a relative path; unstage db/ files."
        lines << "  #{OVERRIDE}"
        lines.join("\n")
      end

      def pre_commit(err: $stderr, git: method(:git), process_table: method(:ps_output),
                     cwd_of: method(:process_cwd), utc_offset: Time.now.utc_offset,
                     machine: local_machine_patterns)
        tz = timezone_offense(utc_offset)
        if tz
          err.puts tz
          return 1
        end
        email = author_email_offense(git.call("config", "user.email").strip)
        if email
          err.puts email
          return 1
        end
        toplevel = git.call("rev-parse", "--show-toplevel").strip
        diff = git.call("diff", "--cached", "--no-color", "--no-ext-diff", "-U0", "--diff-filter=ACMR")
        markers = conflict_markers(diff)
        unless markers.empty?
          err.puts "pre-commit: REFUSED — conflict markers in staged content:"
          markers.first(20).each { |offense| err.puts "  #{offense}" }
          err.puts "  Why: a committed marker is a broken merge shipped; resolve every hunk"
          err.puts "  (all three marker strings — a lone ======= line survives a <<<<<<<-only sweep)."
          err.puts "  #{OVERRIDE}"
          return 1
        end
        shell_offenses = exit_code_offenses(diff, shebang_of: lambda { |path|
          begin
            git.call("show", ":0:#{path}").lines.first
          rescue StandardError
            nil
          end
        })
        unless shell_offenses.empty?
          err.puts "pre-commit: REFUSED — exit-code discipline in staged shell content:"
          shell_offenses.first(20).each { |offense| err.puts "  #{offense}" }
          err.puts "  Why: a shell outcome is never neutral — a swallowed or unworded exit code"
          err.puts "  is how a failed run reads as a finished one."
          err.puts "  #{OVERRIDE}"
          return 1
        end
        added = git.call("diff", "--cached", "--name-only", "--no-renames", "--diff-filter=ACMR").split("\n")
        refusal = machine_refusal(diff, added, machine: machine)
        if refusal
          err.puts refusal
          return 1
        end
        staged = git.call("diff", "--cached", "--name-only", "--no-renames").split("\n")
        hold = rebuild_hold(staged: staged, processes: rebuild_processes(process_table.call),
                            toplevel: toplevel, cwd_of: cwd_of)
        if hold
          err.puts hold
          return 1
        end
        0
      end

      def commit_msg(path, err: $stderr)
        offenses = message_offenses(File.read(path, encoding: Encoding::UTF_8))
        return 0 if offenses.empty?

        err.puts "commit-msg: REFUSED — the message carries what a public surface never does:"
        offenses.each { |offense| err.puts "  #{offense}" }
        err.puts "  Why: commit messages are public; they carry technical content and"
        err.puts "  license-provenance facts only — no AI attribution, no internal workflow ids."
        err.puts "  Rewrite the message (your text is kept in #{path})."
        err.puts "  #{OVERRIDE}"
        1
      end

      def git(*args)
        out, status = Open3.capture2("git", *args)
        raise "git #{args.first} failed" unless status.success?

        out
      end

      def ps_output
        out, = Open3.capture2("ps", "-Ao", "pid=,command=")
        out
      rescue SystemCallError
        ""
      end

      def process_cwd(pid)
        out, = Open3.capture2("lsof", "-a", "-p", pid.to_s, "-d", "cwd", "-Fn")
        line = out.each_line.find { |row| row.start_with?("n") }
        line && line[1..].chomp
      rescue SystemCallError
        nil
      end

      # -- the installer (rake tools:hooks) -------------------------------------

      # +root+ is any checkout of the repo (main or linked worktree).
      class Installer
        def initialize(root:, out: $stdout)
          @root = root
          @out = out
        end

        # Link every hook; idempotent (a correct link is an announced skip).
        # A foreign hook already in place is never clobbered. Returns the
        # per-hook states.
        def install!
          say "== nabu git hooks (rake tools:hooks) — idempotent, re-run freely"
          states = HOOKS.to_h { |hook| [hook, link!(hook)] }
          say "== done — refusals print why; #{OVERRIDE}"
          states
        end

        def status
          HOOKS.to_h do |hook|
            link = File.join(hooks_dir, hook)
            state = if linked?(link, target(hook)) then "installed  #{link} -> #{target(hook)}"
                    elsif File.exist?(link) || File.symlink?(link) then "FOREIGN    #{link}"
                    else "MISSING    (#{link})"
                    end
            ["git hook #{hook}", state]
          end
        end

        def hooks_dir
          @hooks_dir ||= File.expand_path(git("rev-parse", "--git-path", "hooks").strip, @root)
        end

        # The main checkout: the common git dir's parent (a linked
        # worktree's own toplevel would vanish with the worktree).
        def main_root
          @main_root ||= File.dirname(File.expand_path(git("rev-parse", "--git-common-dir").strip, @root))
        end

        def target(hook)
          File.join(main_root, SCRIPT_DIR, hook)
        end

        private

        def link!(hook)
          source = target(hook)
          link = File.join(hooks_dir, hook)
          unless File.file?(source)
            say "   #{hook} — NOT LINKED: #{source} is absent (land script/git-hooks/ on the " \
                "main checkout, then re-run)"
            return :missing_source
          end
          if linked?(link, source)
            say "   #{hook} — present, skipped"
            return :present
          end
          if File.exist?(link) || File.symlink?(link)
            say "   #{hook} — FOREIGN hook at #{link}, not replaced (move it aside and re-run)"
            return :foreign
          end
          FileUtils.mkdir_p(hooks_dir)
          File.symlink(source, link)
          say "   #{hook} — linked #{link} -> #{source}"
          :installed
        end

        def linked?(link, source)
          File.symlink?(link) && File.readlink(link) == source
        end

        def git(*args)
          out, status = Open3.capture2("git", "-C", @root, *args)
          raise Nabu::Error, "git #{args.join(' ')} failed in #{@root}" unless status.success?

          out
        end

        def say(line)
          @out.puts(line)
        end
      end
    end
  end
end
