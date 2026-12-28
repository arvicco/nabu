# frozen_string_literal: true

require "test_helper"
require "nabu/ops/library_processes"

# The look for OTHER processes that write or hold the library
# (Ops::LibraryProcesses, behind `nabu runs others`): read from one `ps`
# listing — here a stubbed one in macOS `ps -axo pid=,tty=,lstart=,command=`
# shape — whether or not a process was started through the run register.
class LibraryProcessesTest < Minitest::Test
  LP = Nabu::Ops::LibraryProcesses

  PS = <<~PS
    17929 ttys003  Sun Dec 27 20:22:28 2026     ruby bin/nabu sync --all
    45331 ??       Mon Dec 28 03:53:23 2026     ruby bin/nabu lect apply-rules
    45332 ??       Mon Dec 28 03:53:24 2026     ruby bin/nabu lect apply-rules --dry-run
    44734 ??       Mon Dec 28 03:53:08 2026     ruby bin/nabu search Gallia est omnis divisa --limit 5
     4683 ttys000  Sat Dec 26 17:00:31 2026     bin/nabu mcp
    45000 ttys006  Mon Dec 28 03:53:16 2026     ruby bin/nabu server
    44723 ??       Mon Dec 28 03:53:07 2026     /bin/zsh -c cd /Users/x/nabu && bin/nabu sync ca-wikisource --accept-long
    50001 ttys002  Mon Dec 28 04:00:00 2026     /opt/homebrew/opt/ruby/bin/ruby /Users/x/nabu/bin/nabu rebuild --incremental
    50002 ttys002  Mon Dec 28 04:00:01 2026     ruby bin/nabu rebuild --dry-run
    50003 ??       Mon Dec 28 04:01:00 2026     /opt/homebrew/opt/ruby/bin/ruby -I /Users/x/nabu/lib -e require 'nabu'; require 'nabu/ops/trickle'; Nabu::Ops::Trickle.child_main(*ARGV) wellcome
    50004 ??       Mon Dec 28 04:02:00 2026     /opt/homebrew/opt/ruby/bin/ruby -I /Users/x/nabu/lib -e require 'nabu'; require 'nabu/ops/long_runs'; Nabu::Ops::LongRuns.run_main(*ARGV) sync ca-wikisource 20261228T040200Z-sync-ca-wikisource
    50005 ttys004  Mon Dec 28 04:03:00 2026     ruby /Users/x/.gem/bin/rake builders:century_terms
    50006 ttys004  Mon Dec 28 04:04:00 2026     ruby bin/nabu index refresh skvr
    50007 ttys004  Mon Dec 28 04:04:30 2026     ruby bin/nabu index doctor
    50008 ttys005  Mon Dec 28 04:05:00 2026     ruby bin/nabu embed
    50009 ttys005  Mon Dec 28 04:05:30 2026     ruby bin/nabu backup
    50010 ttys005  Mon Dec 28 04:06:00 2026     grep nabu sync
    50011 ttys005  Mon Dec 28 04:06:30 2026     ruby bin/nabu runs others
  PS

  def test_every_library_writer_is_found_with_its_pid_start_terminal_and_command
    found = LP.find(PS, own_pid: 50_011)
    assert_equal [17_929, 45_331, 50_001, 50_003, 50_004, 50_005, 50_006, 50_008, 50_009], found.map(&:pid)
    sync = found.first
    assert_equal ["ttys003", "ruby bin/nabu sync --all", "nabu sync"], [sync.tty, sync.command, sync.what]
    assert_equal Time.new(2026, 12, 27, 20, 22, 28), sync.started_at
    assert_equal ["nabu lect apply-rules", "nabu rebuild", "a paced crawl", "a run-register run",
                  "rake builders", "nabu index", "nabu embed", "nabu backup"], found.drop(1).map(&:what)
    assert_nil found[3].tty, "no terminal (ps prints ??)"
  end

  def test_readers_dry_runs_shells_and_this_process_are_left_out
    quiet = <<~PS
      44734 ??       Mon Dec 28 03:53:08 2026     ruby bin/nabu search Gallia
      50002 ttys002  Mon Dec 28 04:00:01 2026     ruby bin/nabu rebuild --dry-run
      44723 ??       Mon Dec 28 03:53:07 2026     /bin/zsh -c bin/nabu sync alpha
      77 ttys001  Mon Dec 28 04:06:30 2026     ruby bin/nabu sync alpha
    PS
    assert_empty LP.find(quiet, own_pid: 77)
    assert_empty LP.find("", own_pid: 1)
  end

  def test_the_line_names_the_process_and_its_run_card_when_it_has_one
    holder = LP.find(PS, own_pid: 1).first
    assert_equal "pid 17929  since #{holder.started_at.utc.strftime('%Y-%m-%d %H:%M UTC')}  ttys003  nabu sync — " \
                 "ruby bin/nabu sync --all", LP.line(holder)
    assert_match(%r{ — ruby bin/nabu sync --all  \(run card X\)\z}, LP.line(holder, card: "X"))
  end
end
