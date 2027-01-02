# frozen_string_literal: true

# The CLI-level rebuild tests run the full rebuild's preflight
# (Nabu::Ops::RebuildPreflight) through `Nabu::CLI.start`. Un-stubbed, its
# writer check reads the box's REAL process table (`ps`) and its pinned-file
# probe the real `lsof`, so a sync running on the box blocked rebuilds
# inside the suite. Every CLI rebuild in the suite instead sees a fixed,
# empty process table and no holders; test/ops/rebuild_preflight_test.rb
# pins the writer logic itself with its own seams. The same +ps_output:+
# seam feeds the sync's mid-rebuild admission (CLI#running_rebuild), so a
# real rebuild running on the box never refuses the suite's CLI syncs.
Nabu::CLI.rebuild_preflight_seams = { ps_output: -> { "" }, holders: ->(_paths) { [] } }.freeze
# The rebuild's stop of the library's own readers never signals a real
# process and never waits on a terminal key inside the suite.
Nabu::CLI.reader_stop_seams = {
  ask: ->(_question) { false }, kill: ->(_signal, _pid) {}, alive: ->(_pid) { false }, sleeper: ->(_seconds) {}
}.freeze
# The rebuild's own verification stage (Ops::RebuildTail) never reads the
# box's real open-file table inside the suite.
Nabu::CLI.rebuild_tail_seams = { verify: { deleted_holders: -> { [] } } }.freeze
