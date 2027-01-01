# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "open3"

module Ops
  # Nabu::Ops::GitHooks — the local hook pack `rake tools:hooks` installs.
  # Each check is anchored to a re-offended discipline: conflict markers
  # committed by a hand-resolved merge (an orphan ======= line survived a
  # <<<<<<<-only sweep), a shared-core commit landing mid-rebuild (it
  # staled every derivation stamp that run minted), and attribution / id
  # leaks in commit messages (caught once only by a manual sweep over a
  # whole phase's commits). Workflow-id samples below are assembled at
  # runtime so this file never carries them literally.
  class GitHooksTest < Minitest::Test
    H = Nabu::Ops::GitHooks
    LT = "<" * 7
    EQ = "=" * 7
    GT = ">" * 7
    ROOT = File.expand_path("../..", __dir__)

    # -- (a) conflict markers in staged content --------------------------------

    def diff_adding(path, *lines)
      header = "diff --git a/#{path} b/#{path}\n--- a/#{path}\n+++ b/#{path}\n@@ -1,0 +3,#{lines.size} @@\n"
      header + lines.map { |line| "+#{line}\n" }.join
    end

    def test_all_three_marker_strings_are_caught_with_their_lines
      offenses = H.conflict_markers(diff_adding("lib/x.rb", "#{LT} HEAD", "a", EQ, "b", "#{GT} theirs"))
      assert_equal ["lib/x.rb:3: #{LT} HEAD", "lib/x.rb:5: #{EQ}", "lib/x.rb:7: #{GT} theirs"], offenses
    end

    def test_an_orphan_separator_alone_is_caught
      assert_equal 1, H.conflict_markers(diff_adding("docs/a.md", "text", EQ)).size
    end

    def test_marker_lookalikes_and_removed_lines_pass
      diff = diff_adding("docs/a.md", "#{EQ}=", "x #{LT}", "#{LT}<") + "-#{EQ}\n"
      assert_empty H.conflict_markers(diff)
    end

    def test_upstream_fixture_bytes_are_exempt
      assert_empty H.conflict_markers(diff_adding("test/fixtures/src/a.txt", EQ))
    end

    def test_non_utf8_diff_bytes_never_crash_the_scan
      # A Windows-1252 fixture (0x93 = curly quote) rides a staged diff as
      # raw bytes; the scan scrubs rather than raising, and still catches a
      # marker on a neighbouring line.
      diff = diff_adding("lib/x.rb", "sm\x93art quote", EQ).force_encoding(Encoding::UTF_8)
      offenses = H.conflict_markers(diff)
      assert_equal 1, offenses.size
      assert_match(%r{lib/x\.rb:4}, offenses.first)
    end

    # -- (b) the mid-rebuild hold -----------------------------------------------

    PS = <<~PS
      101 /bin/zsh -l
      202 ruby bin/nabu rebuild --incremental
      303 ruby bin/nabu rebuild --dry-run
      404 ruby bin/nabu sync perseus --parse-only
      505 git commit -m Hold commits while nabu rebuild runs
      606 /bin/zsh -c git commit -m "nabu rebuild --incremental, held"
      707 /usr/bin/ruby /repo/bin/nabu rebuild
      808 bundle exec nabu rebuild --incremental
    PS

    # The process, never the text: a commit whose message names the
    # command (its own git and shell processes carry the words) is no
    # rebuild; dry runs and other commands are none either.
    def test_rebuild_processes_are_nabu_rebuild_invocations_only
      assert_equal [202, 707, 808], H.rebuild_processes(PS).map(&:first)
    end

    # The hold set is the fingerprint's own stamp-time list.
    HOLD = Nabu::DerivationFingerprint.stamp_time_paths

    def hold(staged, cwd: "/repo", hold_paths: -> { HOLD })
      Dir.mktmpdir do |dir|
        top = File.join(dir, "repo")
        FileUtils.mkdir_p(File.join(top, "sub"))
        where = cwd && File.join(dir, cwd.delete_prefix("/"))
        FileUtils.mkdir_p(where) if where
        return H.rebuild_hold(staged: staged, processes: H.rebuild_processes(PS),
                              toplevel: top, cwd_of: ->(_pid) { where }, hold_paths: hold_paths)
      end
    end

    def test_a_stamp_time_file_commit_during_a_rebuild_of_this_checkout_is_held
      message = hold(["docs/a.md", "lib/nabu/store/indexer.rb"])
      assert_match(/HOLD/, message)
      assert_match(/pid 202/, message)
      assert_match(%r{lib/nabu/store/indexer\.rb}, message)
      assert_match(/--no-verify/, message)
      assert_match(/stamp/, message, "the refusal says WHY")
    end

    def test_migrations_fold_modules_builders_and_config_data_are_held
      ["db/migrate/048_x.rb", "lib/nabu/jpn.rb", "lib/nabu/store/timeline_builder/cdli_dates.rb",
       "config/kind_map.yml", "config/mw_sigla.yml", "lib/nabu/normalize.rb"].each do |path|
        refute_nil hold([path]), path
      end
    end

    # The run pinned every source's code identity at its start
    # (DerivationFingerprint#warm): a commit to the shared core or an
    # adapter stales no stamp the run mints, so it is not held.
    def test_code_pinned_at_run_start_is_not_held
      assert_nil hold(["lib/nabu/adapters/perseus.rb", "lib/nabu/store/loader.rb", "lib/nabu/cli.rb",
                       "docs/a.md", "test/foo_test.rb"])
    end

    # When the fingerprint cannot be read (a broken checkout), every
    # lib/nabu and db/migrate path holds, as before.
    def test_an_unreadable_hold_set_holds_broadly
      refute_nil hold(["lib/nabu/adapters/perseus.rb"], hold_paths: -> {})
      assert_nil hold(["docs/a.md"], hold_paths: -> {})
    end

    def test_the_hook_reads_the_hold_set_from_the_checkout
      assert_equal HOLD, H.stamp_time_paths(ROOT)
      assert_nil H.stamp_time_paths("/nonexistent-checkout")
    end

    def test_a_rebuild_of_another_checkout_does_not_hold_this_one
      assert_nil hold(["lib/nabu/store/indexer.rb"], cwd: "/elsewhere")
    end

    def test_an_unknowable_rebuild_cwd_holds_conservatively
      refute_nil hold(["lib/nabu/store/indexer.rb"], cwd: nil)
    end

    # The hold set is read only while a rebuild runs: every other commit
    # pays nothing for it.
    def test_no_rebuild_no_hold
      assert_nil H.rebuild_hold(staged: ["lib/nabu/jpn.rb"], processes: [], toplevel: "/r", cwd_of: ->(_) {},
                                hold_paths: -> { raise "read only while a rebuild runs" })
    end

    # -- (b2) exit-code discipline in staged shell content ----------------------

    BASH = ->(path) { path.start_with?("script/runner") ? "#!/bin/bash" : "#!/usr/bin/env ruby" }

    def test_a_bare_or_true_in_shell_is_caught_and_a_reasoned_one_passes
      offenses = H.exit_code_offenses(diff_adding("tools/run.sh", "curl -s $url || true"), shebang_of: BASH)
      assert_equal 1, offenses.size
      assert_match(%r{tools/run\.sh:3: a swallowed failure}, offenses.first)
      assert_empty H.exit_code_offenses(
        diff_adding("tools/run.sh", "afplay bell.aiff || true  # sound is best-effort"), shebang_of: BASH
      )
    end

    def test_a_gate_piped_into_tail_then_chained_is_caught_but_a_grep_conditional_passes
      offenses = H.exit_code_offenses(
        diff_adding(".github/workflows/x.yml", "      run: rake lint 2>&1 | tail -1 && git push"),
        shebang_of: BASH
      )
      assert_equal 1, offenses.size
      assert_match(/the pipe's exit/, offenses.first)
      assert_empty H.exit_code_offenses(
        diff_adding("tools/run.sh", "grep -q ready log && echo up"), shebang_of: BASH
      )
    end

    def test_a_neutral_exit_echo_is_caught_and_a_verdict_worded_one_passes
      offenses = H.exit_code_offenses(diff_adding("tools/run.sh", 'echo "ci-exit=$?"'), shebang_of: BASH)
      assert_equal 1, offenses.size
      assert_match(/a neutral exit/, offenses.first)
      assert_empty H.exit_code_offenses(
        diff_adding("tools/run.sh", 'echo "FAILED exit=$rc"', 'echo "ok exit=0"'), shebang_of: BASH
      )
    end

    def test_scope_is_shell_content_only
      assert_empty H.exit_code_offenses(diff_adding("lib/nabu/x.rb", "value || true"), shebang_of: BASH),
                   "ruby is not shell — || true is an expression there"
      assert_empty H.exit_code_offenses(diff_adding("script/helper", "x || true"), shebang_of: BASH),
                   "an extensionless script with a ruby shebang is not shell"
      assert_equal 1, H.exit_code_offenses(diff_adding("script/runner", "x || true"), shebang_of: BASH).size,
                   "an extensionless script with a bash shebang is shell"
      assert_empty H.exit_code_offenses(diff_adding("tools/run.sh", "# historical: x || true"), shebang_of: BASH),
                   "comment lines carry no live pipeline"
    end

    def test_the_tracked_tree_itself_holds_the_exit_code_discipline
      tracked = `git -C #{ROOT} ls-files -z`.split("\0")
      shell = tracked.select do |path|
        next true if path.match?(H::SHELL_FILE)
        next false unless path.match?(H::SCRIPT_FILE)

        full = File.join(ROOT, path)
        File.file?(full) && begin
          File.open(full, &:readline).match?(H::SHELL_SHEBANG)
        rescue EOFError
          false
        end
      end
      refute_empty shell, "the scan must see the repo's shell files (workflows at least)"
      offenses = shell.flat_map do |path|
        File.foreach(File.join(ROOT, path)).with_index(1).filter_map do |line, line_no|
          reason = H.shell_exit_code_offense(line.chomp)
          "#{path}:#{line_no}: #{reason}" if reason
        end
      end
      assert_empty offenses, "tracked shell content must hold the discipline the pre-commit hook enforces"
    end

    # -- (c) commit-message refusals ---------------------------------------------

    # Id-shape fragments, joined at runtime (see the class comment).
    QUEUE = "Q"
    THREAD = "T"
    OWNER = "OWNER"
    MAIL = "email"
    DRAFT = "draft"
    NIGHT = "night"
    MORNING = "morning"
    EVENING = "evening"

    def leaks
      ["Co-Authored-By: Claude Opus <noreply@anthropic.com>",
       "#{0x1F916.chr(Encoding::UTF_8)} Generated with [Claude Code](https://claude.com/claude-code)",
       "see https://claude.ai/code/session_x",
       "per #{H::NUMERO}R-54",
       "carries the #{QUEUE}104 sources",
       "thread #{THREAD}-12 answered",
       "#{OWNER} ACTIONS: none",
       "update the #{MAIL}-register row",
       "the thank-you #{DRAFT} is staged"]
    end

    def test_each_attribution_and_workflow_id_shape_is_refused
      leaks.each do |leak|
        refute_empty H.message_offenses("Add the widget\n\n#{leak}\n"), "must refuse #{leak.inspect}"
      end
    end

    # Time-of-day narrative reveals the clock behind the work (owner rule
    # 2026-11-03); dates are the finest public grain. Specimens composed
    # so this file never matches the patterns it pins.
    def temporal_leaks
      ["thirty-two sources wired in one #{NIGHT}",
       "an over#{NIGHT} window landed the wave",
       "merged by #{EVENING}, wired the next day",
       "the grant arrived this #{MORNING}",
       "wired the batch last #{NIGHT}"]
    end

    def test_time_of_day_narrative_is_refused
      temporal_leaks.each do |leak|
        refute_empty H.message_offenses("Add the widget\n\n#{leak}\n"), "must refuse #{leak.inspect}"
      end
    end

    def test_date_grain_language_passes
      message = "Wire the second wave\n\nAll syncs landed the same day; the census is dated 2026-11-03.\n"
      assert_empty H.message_offenses(message)
    end

    # -- (d) the committer-timezone guard ----------------------------------------

    def test_a_non_utc_offset_is_refused_with_the_fix_line
      offense = H.timezone_offense(3600)
      assert_match(/\+0100/, offense)
      assert_match(/TZ=UTC/, offense)
      assert_match(/--no-verify/, offense)
      assert_match(/-0530/, H.timezone_offense(-19_800))
    end

    def test_utc_passes_the_timezone_guard
      assert_nil H.timezone_offense(0)
    end

    # -- (g) the push guard: every pushed commit's two dates read +0000 ----------

    ZERO = "0" * 40

    def test_push_offenders_name_each_commit_whose_author_or_committer_offset_is_local
      log = "#{'a' * 40} 1798699603 +0000 1798699603 +0000 1\n" \
            "#{'b' * 40} 1798699603 +0100 1798699603 +0000 1\n" \
            "#{'c' * 40} 1798699603 +0000 1798699603 -0530 2\n"
      offenders = H.push_offenders(log)
      assert_equal(%w[b c], offenders.map { |row| row.sha[0] })
      assert_equal "+0100", offenders.first.author_offset
      assert_equal "-0530", offenders.last.committer_offset
      assert offenders.last.merge?
    end

    def test_the_push_refusal_prints_the_one_mending_command_from_the_oldest_offenders_parent
      offenders = H.push_offenders("#{'b' * 40} 1798699603 +0100 1798699603 +0100 1\n" \
                                   "#{'c' * 40} 1798699603 +0100 1798699603 +0000 1\n")
      refusal = H.push_refusal(offenders, root: ->(_sha) { false })
      assert_match(/pre-push: REFUSED/, refusal)
      assert_match(/cccccccccccc author \+0100/, refusal)
      assert_match(/TZ=UTC git rebase --no-ff --rebase-merges --exec .* #{'c' * 40}\^$/, refusal)
      assert_match(/--no-verify/, refusal)
      assert_match(/--root$/, H.push_refusal(offenders, root: ->(_sha) { true }).lines.grep(/git rebase/).first.chomp)
    end

    def test_push_ranges_skip_deletions_and_bound_new_branches_by_the_remote
      lines = "refs/heads/a #{'1' * 40} refs/heads/a #{'2' * 40}\n" \
              "refs/heads/b #{'3' * 40} refs/heads/b #{ZERO}\n" \
              "(delete) #{ZERO} refs/heads/c #{'4' * 40}\n"
      known = ->(sha) { sha != "5" * 40 }
      assert_equal [["#{'2' * 40}..#{'1' * 40}"], ["3" * 40, "--not", "--remotes=origin"]],
                   H.push_ranges(lines, remote: "origin", known: known)
      unknown = "refs/heads/a #{'1' * 40} refs/heads/a #{'5' * 40}\n"
      assert_equal [["1" * 40, "--not", "--remotes=origin"]], H.push_ranges(unknown, remote: "origin", known: known)
    end

    # -- (e) the author-identity guard -------------------------------------------

    def test_a_private_author_email_is_refused_with_the_fix_line
      offense = H.author_email_offense("someone@gmail.com")
      assert_match(/someone@gmail\.com/, offense)
      assert_match(/users\.noreply\.github\.com/, offense)
      assert_match(/--no-verify/, offense)
    end

    def test_the_public_identities_pass_the_author_guard
      assert_nil H.author_email_offense("39557+arvicco@users.noreply.github.com")
      assert_nil H.author_email_offense("arvicco@nabu.ac")
    end

    def test_a_plain_technical_message_passes
      message = "Mine kaikki etymology templates into typed reflex rows\n\n" \
                "The P133 lane (docs/architecture.md section 10) keeps Q-shaped words like Quran.\n"
      assert_empty H.message_offenses(message)
    end

    def test_git_comment_lines_and_the_scissors_tail_are_ignored
      message = "Fix it\n# Co-Authored-By: Claude\n# ------------------------ >8 ------------------------\n" \
                "+Co-Authored-By: Claude\n"
      assert_empty H.message_offenses(message)
    end

    # -- (f) traces of the machine and derived db/ data ---------------------------

    # An invented machine; the running one is exercised end to end below.
    USERS = "/Users"
    MACHINE = Nabu::Ops::MachineTraces.patterns(home: "#{USERS}/ada", account: "ada",
                                                host: "lovelace", email: nil)

    def test_a_staged_home_path_is_refused_with_file_and_line
      diff = diff_adding("docs/mcp.md", "plain", "--env BUNDLE_GEMFILE=#{USERS}/ada/Dev/nabu/Gemfile")
      assert_equal ["docs/mcp.md:4: this machine's home directory"],
                   H.machine_trace_offenses(diff, patterns: MACHINE).first(1)
      refusal = H.machine_refusal(diff, [], machine: MACHINE)
      assert_match(%r{docs/mcp\.md:4}, refusal)
      refute_match(%r{#{USERS}/ada}, refusal, "the refusal never echoes the value")
      assert_match(/--no-verify/, refusal)
    end

    def test_a_staged_host_name_in_its_host_shape_is_refused
      assert_equal 1, H.machine_trace_offenses(diff_adding("a.md", "ssh lovelace.local"), patterns: MACHINE).size
      assert_empty H.machine_trace_offenses(diff_adding("a.md", "the Lovelace notes"), patterns: MACHINE)
    end

    def test_derived_db_paths_are_refused_and_migrations_pass
      staged = %w[db/canonical_identities.json db/catalog.sqlite3 db/migrate/120_x.rb db/ledger_migrate/018_y.rb
                  lib/nabu/db.rb]
      assert_equal %w[db/canonical_identities.json db/catalog.sqlite3], H.derived_db_paths(staged)
      assert_match(%r{db/catalog\.sqlite3: derived data}, H.machine_refusal("", staged, machine: MACHINE))
      assert_nil H.machine_refusal("", %w[db/migrate/120_x.rb], machine: MACHINE)
    end

    def test_a_message_carrying_the_machine_or_a_local_offset_is_refused
      offenses = H.message_offenses("Fix the path\n\nwas #{USERS}/ada/Dev/nabu\n", machine: MACHINE)
      assert_equal ["this machine's home directory: message line 3"], offenses.first(1)
      offset = "+03:00" # split from its timestamp so this file never matches the pattern
      assert_includes H.message_offenses("Stamp it\n\nat 2026-12-24T10:00:00#{offset}\n", machine: MACHINE),
                      "a timestamp with a local time-zone offset: message line 3"
      assert_empty H.message_offenses("Stamp it\n\nat 2026-12-24T10:00:00Z\n", machine: MACHINE)
    end

    # -- the installer + the real hooks end to end --------------------------------

    # TZ pinned to UTC by default — the house committer-timezone rule the
    # pre-commit hook now enforces; the refusal e2e passes its own zone.
    def git!(dir, *, zone: "UTC")
      out, err, status = Open3.capture3({ "TZ" => zone }, "git", "-C", dir, "-c", "user.name=t",
                                        "-c", "user.email=1+t@users.noreply.github.com",
                                        "-c", "commit.gpgsign=false", *)
      [status.success?, out + err]
    end

    # A scratch repo carrying the tracked hook scripts and their module at
    # the real relative paths (the hooks resolve lib/ from their realpath).
    def with_repo
      Dir.mktmpdir("hooks") do |dir|
        repo = File.join(dir, "repo")
        FileUtils.mkdir_p(repo)
        git!(repo, "init", "-q", "-b", "main")
        H::HOOKS.each do |hook|
          FileUtils.mkdir_p(File.join(repo, H::SCRIPT_DIR))
          FileUtils.cp(File.join(ROOT, H::SCRIPT_DIR, hook), File.join(repo, H::SCRIPT_DIR, hook))
        end
        %w[lib/nabu/ops/git_hooks.rb lib/nabu/ops/machine_traces.rb lib/nabu/errors.rb].each do |rel|
          FileUtils.mkdir_p(File.dirname(File.join(repo, rel)))
          FileUtils.cp(File.join(ROOT, rel), File.join(repo, rel))
        end
        yield repo
      end
    end

    def test_install_links_every_hook_idempotently_into_the_main_checkout
      with_repo do |repo|
        out = StringIO.new
        states = H::Installer.new(root: repo, out: out).install!
        assert_equal({ "pre-commit" => :installed, "pre-merge-commit" => :installed,
                       "commit-msg" => :installed, "pre-push" => :installed }, states)
        link = File.join(repo, ".git", "hooks", "pre-commit")
        assert File.symlink?(link)
        assert_equal File.join(File.realpath(repo), H::SCRIPT_DIR, "pre-commit"), File.realpath(link)

        again = H::Installer.new(root: repo, out: out).install!
        assert_equal(%i[present present present present], again.values)
        assert(H::Installer.new(root: repo, out: out).status.values.all? { |s| s.start_with?("installed") })
      end
    end

    def test_a_foreign_hook_is_never_clobbered
      with_repo do |repo|
        foreign = File.join(repo, ".git", "hooks", "commit-msg")
        File.write(foreign, "#!/bin/sh\nexit 0\n")
        states = H::Installer.new(root: repo, out: StringIO.new).install!
        assert_equal :foreign, states["commit-msg"]
        assert_equal "#!/bin/sh\nexit 0\n", File.read(foreign)
      end
    end

    def test_a_linked_worktree_install_targets_the_main_checkout
      with_repo do |repo|
        git!(repo, "add", "-A")
        git!(repo, "commit", "-q", "-m", "Seed")
        lane = File.join(File.dirname(repo), "lane")
        assert git!(repo, "worktree", "add", "-q", "-b", "lane", lane).first
        installer = H::Installer.new(root: lane, out: StringIO.new)
        installer.install!
        assert_equal File.join(File.realpath(repo), H::SCRIPT_DIR, "pre-commit"),
                     File.realpath(File.join(installer.hooks_dir, "pre-commit"))
      end
    end

    def test_the_installed_hooks_refuse_markers_and_attribution_and_pass_clean_commits
      with_repo do |repo|
        H::Installer.new(root: repo, out: StringIO.new).install!
        File.write(File.join(repo, "a.md"), "one\n#{EQ}\ntwo\n")
        git!(repo, "add", "-A")
        ok, out = git!(repo, "commit", "-q", "-m", "Add a")
        refute ok, "a staged marker must refuse the commit"
        assert_match(/conflict markers.*a\.md:2/m, out)
        assert_match(/--no-verify/, out)

        File.write(File.join(repo, "a.md"), "one\ntwo\n")
        git!(repo, "add", "-A")
        ok, out = git!(repo, "commit", "-q", "-m", "Add a\n\nCo-Authored-By: Claude <noreply@anthropic.com>")
        refute ok, "an attribution trailer must refuse the commit"
        assert_match(/AI co-author trailer/, out)

        # The hooks' cost is the processor time the commit's processes
        # spend (git and both hooks, every child waited for): a loaded box
        # stretches the wall clock by however long the processes wait to
        # run, never their own work, so the budget is read on the work.
        before = Process.times
        ok, out = git!(repo, "commit", "-q", "-m", "Add a")
        after = Process.times
        spent = (after.cutime + after.cstime) - (before.cutime + before.cstime)
        assert ok, out
        assert_operator spent, :<, 5, "both hooks together stay cheap (budget <1s of processor time; slack)"
      end
    end

    def test_the_installed_hooks_refuse_a_local_timezone_commit
      with_repo do |repo|
        H::Installer.new(root: repo, out: StringIO.new).install!
        File.write(File.join(repo, "a.md"), "one\n")
        git!(repo, "add", "-A")
        ok, out = git!(repo, "commit", "-q", "-m", "Add a", zone: "Europe/Vienna")
        refute ok, "a non-UTC commit must refuse (it stamps the zone into public history)"
        assert_match(/TZ=UTC/, out)
        ok, out = git!(repo, "commit", "-q", "-m", "Add a")
        assert ok, out
      end
    end

    # The running machine's own home path, assembled at runtime.
    def test_the_installed_hooks_refuse_this_machines_home_path_and_derived_db_files
      with_repo do |repo|
        H::Installer.new(root: repo, out: StringIO.new).install!
        File.write(File.join(repo, "a.md"), "one\nrun #{Dir.home}/Dev/nabu/bin/nabu\n")
        git!(repo, "add", "-A")
        ok, out = git!(repo, "commit", "-q", "-m", "Add a")
        refute ok, "a staged home path must refuse the commit"
        assert_match(/a\.md:2: this machine's home directory/, out)

        File.write(File.join(repo, "a.md"), "one\nrun /path/to/nabu/bin/nabu\n")
        FileUtils.mkdir_p(File.join(repo, "db"))
        File.write(File.join(repo, "db", "memo.json"), "{}\n")
        git!(repo, "add", "-A")
        ok, out = git!(repo, "commit", "-q", "-m", "Add a")
        refute ok, "a staged derived db/ file must refuse the commit"
        assert_match(%r{db/memo\.json: derived data}, out)

        git!(repo, "rm", "-q", "--cached", "db/memo.json")
        ok, out = git!(repo, "commit", "-q", "-m", "Add a\n\nRan from #{Dir.home}/Dev/nabu")
        refute ok, "a message carrying the home path must refuse the commit"
        assert_match(/home directory: message line 3/, out)

        ok, out = git!(repo, "commit", "-q", "-m", "Add a")
        assert ok, out
      end
    end

    # git fires pre-merge-commit, not pre-commit, for a `git merge` —
    # without the extra hook a merge bypasses every pre-commit guard
    # (caught live on the first lane pick after the timezone guard).
    def test_a_merge_commit_passes_the_same_guards
      with_repo do |repo|
        H::Installer.new(root: repo, out: StringIO.new).install!
        File.write(File.join(repo, "a.md"), "one\n")
        git!(repo, "add", "-A")
        git!(repo, "commit", "-q", "-m", "Seed")
        git!(repo, "checkout", "-q", "-b", "lane")
        File.write(File.join(repo, "b.md"), "two\n")
        git!(repo, "add", "-A")
        git!(repo, "commit", "-q", "-m", "Lane work")
        git!(repo, "checkout", "-q", "main")
        ok, out = git!(repo, "merge", "--no-ff", "--no-edit", "lane", zone: "Europe/Vienna")
        refute ok, "a non-UTC merge commit must refuse like any commit"
        assert_match(/TZ=UTC/, out)
        # The refusal holds the merge staged (MERGE_HEAD); concluding it
        # in UTC is the documented fix and goes through pre-commit.
        assert File.exist?(File.join(repo, ".git", "MERGE_HEAD"))
        ok, out = git!(repo, "commit", "-q", "--no-edit")
        assert ok, out
      end
    end

    # A cherry-pick, rebase or merge conclusion stamps the local zone with no
    # commit hook in the way; the push is the last gate before public
    # history. The printed mend is run verbatim and the push then passes.
    def test_the_installed_pre_push_refuses_a_local_offset_and_its_printed_mend_clears_it
      with_repo do |repo|
        remote = File.join(File.dirname(repo), "remote.git")
        git!(File.dirname(repo), "init", "-q", "--bare", remote)
        git!(repo, "remote", "add", "origin", remote)
        H::Installer.new(root: repo, out: StringIO.new).install!
        File.write(File.join(repo, "a.md"), "one\n")
        git!(repo, "add", "a.md")
        assert git!(repo, "commit", "-q", "-m", "Seed").first
        ok, out = git!(repo, "push", "-q", "origin", "main")
        assert ok, "a UTC history pushes: #{out}"

        File.write(File.join(repo, "b.md"), "two\n")
        git!(repo, "add", "b.md")
        assert git!(repo, "commit", "-q", "--no-verify", "-m", "Add b", zone: "Europe/Vienna").first
        File.write(File.join(repo, "c.md"), "three\n")
        git!(repo, "add", "c.md")
        assert git!(repo, "commit", "-q", "-m", "Add c").first
        ok, out = git!(repo, "push", "-q", "origin", "main")
        refute ok, "a pushed commit carrying a local offset must refuse the push"
        assert_match(/pre-push: REFUSED/, out)
        mend = out.lines.map(&:strip).find { |line| line.start_with?("TZ=UTC git rebase") }
        refute_nil mend, out

        _, mend_out, status = Open3.capture3({ "TZ" => "UTC", "GIT_CONFIG_PARAMETERS" => git_params },
                                             "sh", "-c", mend.delete_prefix("TZ=UTC "), chdir: repo)
        assert status.success?, mend_out
        _, dates = git!(repo, "log", "--format=%ad %cd", "--date=raw")
        assert(dates.split.each_slice(2).none? { |_epoch, zone| zone != "+0000" }, dates)
        ok, out = git!(repo, "push", "-q", "origin", "main")
        assert ok, "the mended history pushes: #{out}"
      end
    end

    def git_params
      "'user.name=t' 'user.email=1+t@users.noreply.github.com' 'commit.gpgsign=false'"
    end

    def test_a_live_rebuild_of_this_checkout_is_detected_from_the_process_table
      with_repo do |repo|
        H::Installer.new(root: repo, out: StringIO.new).install!
        FileUtils.mkdir_p(File.join(repo, "lib/nabu/store"))
        File.write(File.join(repo, "lib/nabu/store/x.rb"), "# x\n")
        git!(repo, "add", "-A")
        # A stand-in process that IS `ruby bin/nabu rebuild`, running from
        # the scratch checkout (whose lib/ holds no fingerprint: the broad
        # fallback holds).
        FileUtils.mkdir_p(File.join(repo, "bin"))
        File.write(File.join(repo, "bin", "nabu"), "sleep 30\n")
        pid = Process.spawn("ruby", "bin/nabu", "rebuild", chdir: repo)
        begin
          ok, out = git!(repo, "commit", "-q", "-m", "Touch the core")
          refute ok, "a core commit under a live rebuild must hold"
          assert_match(/HOLD.*pid #{pid}/m, out)
        ensure
          Process.kill("TERM", pid)
          Process.wait(pid)
        end
        ok, out = git!(repo, "commit", "-q", "-m", "Touch the core")
        assert ok, "the hold lifts when the rebuild exits: #{out}"
      end
    end
  end
end
