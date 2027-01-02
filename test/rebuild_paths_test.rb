# frozen_string_literal: true

require "test_helper"

# Replay-path stage parity. Three paths re-derive the corpus-wide lanes:
# the full rebuild (Rebuild#run — the reference), the incremental rebuild
# (IncrementalRebuild), and the in-phase builder pass (builders:refresh,
# Ops::BuilderRefresh). Anchor: a derived lane wired into the full rebuild
# but absent from the other two — the timeline rebuild in those paths
# dropped the artifact-script axis rows and nothing restored them until
# the next full rebuild; served queries silently lost the lane.
#
# Every stage the full rebuild runs must appear in the incremental path
# AND in builders:refresh, or carry a declared exemption with its reason.
# A new lane added to Rebuild#run alone fails here until every path is
# wired (or the exemption is argued in writing).
#
# The stage list is read from the SOURCE: Rebuild's stage plan
# (Rebuild#corpus_plan) declares each corpus stage (`plan.stage("<name>"`)
# and calls each post-load replay (`replay_<lane>(db`); the full run's
# tail (Ops::RebuildTail#stages) declares the stages it runs on the built
# library (`tail.stage("<name>"`). The incremental path runs the tail's
# incremental part (the `mode == :incremental` block), read with it.
# Reading the source rather than extracting the list into a constant
# keeps rebuild.rb untouched — it sits in the derivation fingerprint's
# shared core, where any edit dirties every source stamp.
class RebuildPathsTest < Minitest::Test
  LIB = File.expand_path("../lib/nabu", __dir__)
  FULL = File.join(LIB, "rebuild.rb")
  TAIL = File.join(LIB, "ops", "rebuild_tail.rb")
  PATHS = {
    incremental: File.join(LIB, "incremental_rebuild.rb"),
    refresh: File.join(LIB, "ops", "builder_refresh.rb")
  }.freeze

  ANNOUNCED = /(?:progress&|plan|tail)\.stage\("([^"#]+)"/
  REPLAY_CALL = /(?:^\s+|\{ )(replay_\w+)\(db\b/ # bare, or inside a profiled block

  # A stage a path runs without announcing it, recognized by its call.
  EVIDENCE = {
    "analyze" => /Store\.analyze!/
  }.freeze

  # Stages a path deliberately does not run (stage => reason).
  EXEMPT = {
    incremental: {
      "replay findings" => "names older replays' quarantines from a freshly rebuilt catalogue's journal; an " \
                           "incremental replay records its own findings as it loads",
      "embed census" => "the vector coverage is kept per source by every load; only the full rebuild drops " \
                        "the catalogue it lives in",
      "verify" => "rake rebuild:verify proves a FULL run against the census taken before it",
      "backup" => "follows a verified full run; the incremental changes nothing the backup copies"
    },
    refresh: {
      "replay findings" => "a rebuild-replay record; a builder pass replays nothing",
      "embed census" => "the vector coverage is kept per source by every load; a builder pass drops nothing",
      "library state" => "recorded by the syncs and rebuilds that move the library; a builder pass changes " \
                         "no document",
      "verify" => "rake rebuild:verify proves a FULL run against the census taken before it",
      "backup" => "follows a verified full run; a builder pass changes nothing the backup copies",
      "hiero postings" => "f(canonical/aed) alone — no builder-side input; the aed post-sync " \
                          "hook (SyncRunner) re-derives it whenever its only input changes",
      "sign concordances" => "f(canonical/osl) alone — no builder-side input; the osl post-sync " \
                             "hook (SyncRunner) re-derives it whenever its only input changes",
      "han keys" => "f(canonical/unihan) alone — no builder-side input; the unihan post-sync " \
                    "hook (SyncRunner) re-derives it whenever its only input changes",
      "lect journal" => "written through the lect CLIs in-phase (apply-rules, assign, withdraw) " \
                        "and re-minted wholesale by both rebuild flavors; refresh projects the " \
                        "lect facet FROM it and never re-mints it",
      "lects wal checkpoint" => "folds the write-ahead file the journal's wholesale re-mint leaves " \
                                "behind; refresh never re-mints the journal, so it leaves none",
      "source stats" => "maintained by the loader hooks at every sync; a builder pass changes " \
                        "no document or passage row",
      "fulltext index" => "maintained per source at sync time; index-core drift is the " \
                          "incremental rebuild's covering mechanism, never a builder pass",
      "links" => "the sync-time reference lane plus the batch link CLIs write it live; only " \
                 "a rebuild re-mines it wholesale",
      "analyze" => "planner statistics, not derived content",
      "replay_enrichments" => "each enrichment producer re-runs post-sync (SyncRunner)",
      "replay_place_index" => "each place-index producer re-runs post-sync (SyncRunner)",
      "replay_person_index" => "each person-index producer re-runs post-sync (SyncRunner)"
    }
  }.freeze

  # LIVE DEFECTS this guard found on arrival — NOT exemptions. Each entry
  # names a lane a path drops; the test asserts the gap still exists, so
  # the fix that closes it must also strike its entry here.
  KNOWN_GAPS = {
    incremental: {}
  }.freeze

  def full_stages
    @full_stages ||= begin
      source = File.read(FULL)
      run = source[/^    def run\(.*?^    end$/m] or flunk "Rebuild#run not found in #{FULL}"
      plan = source[/^    def corpus_plan\(.*?^    end$/m] or flunk "Rebuild#corpus_plan not found in #{FULL}"
      tail = File.read(TAIL)[/^      def stages\(.*?^      end$/m] or flunk "RebuildTail#stages not found"
      body = run + plan + tail
      announced = body.scan(ANNOUNCED).flatten.map { |name| name.split(" — ").first }
      (announced + body.scan(REPLAY_CALL).flatten).uniq
    end
  end

  def covers?(source, stage)
    source.include?("stage(\"#{stage}") || source.include?("#{stage}(") ||
      EVIDENCE.fetch(stage, nil)&.match?(source)
  end

  def uncovered(path)
    source = File.read(PATHS.fetch(path))
    if path == :incremental
      tail = File.read(TAIL)
      # the stages every mode runs (before the first mode branch), and the incremental branch
      source += tail[/^      def stages\(.*?^        if mode ==/m].to_s
      source += tail[/^\s+if mode == :incremental$.*?^\s+end$/m].to_s
    end
    full_stages.reject { |stage| covers?(source, stage) }
  end

  def test_the_full_rebuild_stage_list_reads_whole
    assert_operator full_stages.size, :>=, 20, "the stage scan lost Rebuild#run: #{full_stages.inspect}"
    ["timeline", "facets", "lect facets", "fulltext index", "analyze", "replay_person_index", "hiero postings",
     "form tables", "verify", "backup"].each do |stage|
      assert_includes full_stages, stage
    end
  end

  def test_incremental_and_refresh_cover_every_full_rebuild_stage
    PATHS.each_key do |path|
      declared = EXEMPT.fetch(path).keys + KNOWN_GAPS.fetch(path, {}).keys
      missing = uncovered(path) - declared
      assert_empty missing,
                   "#{path} path never runs full-rebuild stage(s) #{missing.inspect} — wire them " \
                   "into #{File.basename(PATHS[path])} (or declare an exemption with its reason)"
    end
  end

  def test_exemptions_and_known_gaps_stay_honest
    PATHS.each_key do |path|
      gaps = uncovered(path)
      (EXEMPT.fetch(path).keys + KNOWN_GAPS.fetch(path, {}).keys).each do |stage|
        assert_includes full_stages, stage, "#{path}: #{stage.inspect} is no full-rebuild stage"
        assert_includes gaps, stage,
                        "#{path} now runs #{stage.inspect} — strike its exemption / known-gap entry"
      end
    end
    EXEMPT.each_value { |stages| stages.each_value { |reason| refute_empty reason.strip } }
  end
end
