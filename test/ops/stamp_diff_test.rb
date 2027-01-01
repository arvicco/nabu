# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "json"
require "stringio"
require "tmpdir"

module Ops
  # Nabu::Ops::StampDiff (`rake stamps:rebless_by_diff`): a stamp is
  # rewritten only when the stored stamp is the base commit's own and the
  # running formula finds nothing the source depends on moved since. The
  # base trees are commits of a temporary repository holding this
  # checkout's lib/, db/migrate/ and config/ with designed edits:
  #
  # - FORMULA_BASE: the base formula carves one more file out of the core
  #   (so every stored stamp reads dirty against the running formula) and
  #   perseus_latin.rb differs from the running code;
  # - INDEX_BASE: the same, plus an index-side edit (the index gate).
  class StampDiffTest < Minitest::Test
    include StoreTestDB

    ROOT = File.expand_path("../..", __dir__)

    REBLESSED = "etcbc-syriac" # nothing it depends on moved: only the formula
    CODE_MOVED = "perseus-latin" # its adapter differs at the base
    FOREIGN_STAMP = "bhsa" # a stamp the base code did not mint
    CANONICAL_MOVED = "dss" # canonical bytes changed since stamping
    SLUGS = [REBLESSED, CODE_MOVED, FOREIGN_STAMP, CANONICAL_MOVED].freeze

    class << self
      def repo = (@repo ||= build_repo)

      private

      def build_repo
        dir = Dir.mktmpdir("nabu-stamp-diff-repo")
        Minitest.after_run { FileUtils.remove_entry(dir) }
        Nabu::StampDiffRepo.copy(ROOT, dir)
        git(dir, "init", "-q")
        edit(dir, "lib/nabu/derivation_fingerprint.rb", "      store/run_recorder.rb\n",
             "      store/run_recorder.rb store/loader.rb\n")
        File.write(File.join(dir, "lib/nabu/adapters/perseus_latin.rb"), "# a base-side edit\n", mode: "a")
        formula = commit(dir, "formula base")
        File.write(File.join(dir, "lib/nabu/store/indexer.rb"), "# an index-side edit\n", mode: "a")
        { dir: dir, formula: formula, index: commit(dir, "index base") }
      end

      def edit(dir, rel, from, to)
        path = File.join(dir, rel)
        text = File.read(path)
        raise "#{rel}: #{from.inspect} not found" unless text.include?(from)

        File.write(path, text.sub(from, to))
      end

      def commit(dir, message)
        git(dir, "add", "-A")
        git(dir, "-c", "user.name=test", "-c", "user.email=test@example.invalid", "commit", "-q", "-m", message)
        git(dir, "rev-parse", "HEAD").strip
      end

      def git(dir, *) = Nabu::Shell.run("git", "-C", dir, *)
    end

    def setup
      @root = Dir.mktmpdir("nabu-stamp-diff")
      @canonical = File.join(@root, "canonical")
      SLUGS.each do |slug|
        FileUtils.mkdir_p(File.join(@canonical, slug))
        File.write(File.join(@canonical, slug, "text.txt"), "#{slug}\n")
      end
      @config = Nabu::Config.new(canonical_dir: @canonical, db_dir: File.join(@root, "db"),
                                 sources_path: File.join(ROOT, "config", "sources"), config_path: "(test)")
      @registry = Nabu::SourceRegistry.load(@config.sources_path)
      @catalog = store_test_db
      @ledger = Nabu::Store::Ledger.migrate!(Nabu::Store::Ledger.connect("sqlite::memory:"))
      mint_base_stamps(repo[:formula])
    end

    def teardown
      @ledger&.disconnect
      FileUtils.remove_entry(@root)
    end

    def test_a_formula_only_drift_is_reblessed_and_everything_else_is_named
      derived = stamp(REBLESSED)[:stamped_at]
      result = instrument.run(base: repo[:formula], out: StringIO.new)

      assert_equal :rebless, verdict(result, REBLESSED).state
      assert_equal [REBLESSED], result.written
      assert_equal current(REBLESSED).combined, stamp(REBLESSED)[:fingerprint], "the running code's own stamp"
      assert_equal derived, stamp(REBLESSED)[:stamped_at], "a re-stamp by proof is not a replay: stamped_at stays"
      assert_match(/moved since the base: parser/, verdict(result, CODE_MOVED).detail)
      assert_match(/not the base's/, verdict(result, FOREIGN_STAMP).detail)
      assert_match(/canonical bytes changed/, verdict(result, CANONICAL_MOVED).detail)
      [CODE_MOVED, FOREIGN_STAMP, CANONICAL_MOVED].each do |slug|
        assert_equal @minted.fetch(slug), stamp(slug)[:fingerprint], "#{slug} keeps its stamp"
      end
      row = @ledger[:rebuild_runs].order(:id).last
      assert_equal "stamp-diff", row[:mode]
      refute_nil row[:completed_at]
    end

    def test_a_dry_run_prints_the_verdicts_and_writes_nothing
      before = @catalog[:derivation_stamps].order(:slug).all
      out = StringIO.new
      result = instrument.run(base: repo[:formula], dry_run: true, out: out)

      assert_equal :rebless, verdict(result, REBLESSED).state
      assert_empty result.written
      assert_equal before, @catalog[:derivation_stamps].order(:slug).all
      assert_equal 0, @ledger[:rebuild_runs].count
      refute File.exist?(File.join(@config.db_dir, Nabu::CanonicalIdentityCache::FILENAME)), "no memo written"
      assert_match(/would\s+#{REBLESSED}/, out.string)
      assert_match(/dirty\s+#{CODE_MOVED} — /, out.string)
      assert_match(/1 would be reblessed · 3 left dirty/, out.string)
    end

    def test_the_index_gate_holds_every_source_back
      result = instrument.run(base: repo[:index], dry_run: true, out: StringIO.new)

      refute result.index_gate
      assert_match(/index code moved/, verdict(result, REBLESSED).detail)
      assert_empty result.of(:rebless)
    end

    def test_it_refuses_while_another_writer_runs
      busy = instrument(writers: -> { ["catalog write window: held by somebody (pid 1)"] })
      error = assert_raises(Nabu::Error) { busy.run(base: repo[:formula], out: StringIO.new) }

      assert_match(/REFUSED while another library writer runs/, error.message)
      assert_equal @minted.fetch(REBLESSED), stamp(REBLESSED)[:fingerprint]
    end

    def test_the_base_defaults_to_the_last_completed_full_rebuild
      error = assert_raises(Nabu::Error) { instrument.run(dry_run: true, out: StringIO.new) }
      assert_match(/no base/, error.message)

      id = Nabu::Store::RebuildRuns.start!(@ledger, mode: "full", planned_stages: [], git_sha: repo[:formula])
      Nabu::Store::RebuildRuns.complete!(@ledger, id)
      assert_equal repo[:formula], instrument.run(dry_run: true, out: StringIO.new).base
    end

    # `rake rebuild:verify`'s use: read-only, per slug, whether the STORED
    # stamp is the base commit's own — over the canonical identity the
    # stamp records, so a canonical move since stamping hides nothing.
    def test_prove_names_the_stamps_the_base_minted_and_writes_nothing
      before = @catalog[:derivation_stamps].order(:slug).all
      proofs = instrument.prove(base: repo[:formula], slugs: [CODE_MOVED, CANONICAL_MOVED, FOREIGN_STAMP, "nowhere"])

      assert proofs.fetch(CODE_MOVED).proven, proofs.fetch(CODE_MOVED).detail
      assert proofs.fetch(CANONICAL_MOVED).proven, "the stamp's own canonical identity reproduces it"
      refute proofs.fetch(FOREIGN_STAMP).proven
      assert_match(/not the base's/, proofs.fetch(FOREIGN_STAMP).detail)
      refute proofs.fetch("nowhere").proven
      assert_match(/no stamp/, proofs.fetch("nowhere").detail)
      assert_equal before, @catalog[:derivation_stamps].order(:slug).all
      assert_equal 0, @ledger[:rebuild_runs].count
      refute File.exist?(File.join(@config.db_dir, Nabu::CanonicalIdentityCache::FILENAME)), "no memo written"
      assert_equal repo[:index], instrument.head
    end

    # `rake rebuild:verify`'s use for the two sentinels: the builders and
    # index-core digests the base commit's own code mints, read-only.
    def test_base_digests_are_the_base_codes_own_sentinel_digests
      before = @catalog[:derivation_stamps].order(:slug).all
      formula = instrument.base_digests(base: repo[:formula])
      index = instrument.base_digests(base: repo[:index])

      assert_equal Nabu::DerivationFingerprint.builders_digest, formula.builders, "no builder file differs"
      assert_equal Nabu::DerivationFingerprint.index_core_digest, formula.index
      assert_equal formula.builders, index.builders
      refute_equal formula.index, index.index, "the index base edits indexer.rb"
      assert_match(/\A\h{64}\z/, index.index)
      assert_equal before, @catalog[:derivation_stamps].order(:slug).all
      assert_equal 0, @ledger[:rebuild_runs].count
    end

    private

    def repo = self.class.repo

    def instrument(writers: -> { [] })
      Nabu::Ops::StampDiff.new(config: @config, registry: @registry, catalog: @catalog, ledger: @ledger,
                               writers: writers, repo_dir: repo[:dir])
    end

    def verdict(result, slug) = result.verdicts.find { |candidate| candidate.slug == slug }

    def stamp(slug) = Nabu::Store::DerivationStamp.fetch(@catalog, slug)

    def current(slug)
      Nabu::DerivationFingerprint.new(config: @config)
                                 .for_source(@registry[slug], languages: languages(slug))
    end

    def languages(slug) = Nabu::Store::DerivationStamp.derived_languages(@catalog, slug)&.to_a

    # The stamps the base's own rebuild would have minted: the base code's
    # fingerprint (the probe over the base tree) on today's canonical bytes.
    # Then one stamp is swapped for a foreign one and one source's canonical
    # bytes move.
    def mint_base_stamps(base)
      identities = SLUGS.to_h do |slug|
        [slug, Nabu::DerivationFingerprint.canonical_identity(@config.source_workdir(slug))]
      end
      tree = File.join(@root, "base")
      FileUtils.mkdir_p(tree)
      Nabu::Shell.run("git", "-C", repo[:dir], "archive", "-o", "#{tree}.tar", base, "lib", "db/migrate", "config")
      Nabu::Shell.run("tar", "-xf", "#{tree}.tar", "-C", tree)
      input = { "sources" => SLUGS.to_h do |slug|
        [slug, { "canonical_identity" => identities[slug], "languages" => languages(slug) }]
      end }
      output = Nabu::Shell.run_with_input(RbConfig.ruby, Nabu::Ops::StampDiff::PROBE, tree,
                                          input: JSON.generate(input))
      probed = JSON.parse(output.force_encoding(Encoding::UTF_8)).fetch("sources")
      @minted = SLUGS.to_h { |slug| [slug, stamp_from(slug, identities[slug], probed.fetch(slug))] }
      @catalog[:derivation_stamps].where(slug: FOREIGN_STAMP).update(fingerprint: "0" * 64)
      @minted[FOREIGN_STAMP] = "0" * 64
      File.write(File.join(@canonical, CANONICAL_MOVED, "text.txt"), "moved since stamping\n")
    end

    def stamp_from(slug, identity, probed)
      fingerprint = Nabu::DerivationFingerprint::Fingerprint.new(
        canonical_identity: identity, parser_digest: probed.fetch("parser_digest"),
        fold_digest: probed.fetch("fold_digest"), migration_level: probed.fetch("migration_level"),
        config_json: probed.fetch("config_json")
      )
      assert_equal probed.fetch("combined"), fingerprint.combined
      Nabu::Store::DerivationStamp.stamp!(@catalog, slug: slug, fingerprint: fingerprint)
      fingerprint.combined
    end
  end
end

module Nabu
  # The tree a StampDiff test repository commits: this checkout's lib/,
  # db/migrate/ and config/ (the paths the instrument archives).
  module StampDiffRepo
    module_function

    def copy(root, dir)
      Nabu::Ops::StampDiff::ARCHIVED.each do |rel|
        target = File.join(dir, rel)
        FileUtils.mkdir_p(File.dirname(target))
        FileUtils.cp_r(File.join(root, rel), target)
      end
    end
  end
end
