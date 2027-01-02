# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# A full rebuild of a small library built from real fixtures, driven
# through the whole tail a `nabu rebuild` runs (Ops::RebuildTail), over a
# library the previous code built (fold version 1) and in a process that
# adopted that library's fold before the run, as the command's openers
# do. What the rebuilt library must be: the run row complete with every
# planned stage recorded, the current fold version on every database
# file, the Tamil Lexicon's two headwords the old fold merged kept apart
# (their entries parsed in the parent, the Tamil passages in forked parse
# workers), the lemma rollup the one-statement form's rows, and the
# verification passed.
class RebuildEndToEndTest < Minitest::Test
  FOLD = Nabu::Store::FoldVersion
  NITI_LINE = "நேரென ஈராறு நீதி நெடும் போகங்"
  NATI_LINE = "தில்லைச் சிதம்பரமும் நதி"

  # Tamil lines in forked parse workers (the rebuild's parallel replay).
  class TamilAdapter < TestAdapter
    def self.parallel_parse? = true
    def language = "tam"
  end

  def setup
    @root = Dir.mktmpdir("nabu-rebuild-e2e")
    @canonical = File.join(@root, "canonical")
    @sources_path = File.join(@root, "sources.yml")
    File.write(@sources_path, <<~YAML)
      ainu-ud:
        adapter: Nabu::Adapters::AinuUd
        cjk_index: true
      madras-lexicon:
        adapter: Nabu::Adapters::MadrasLexicon
      tamil:
        adapter: RebuildEndToEndTest::TamilAdapter
    YAML
    copy_fixture("ainu-ud", "ainu-ud")
    copy_fixture(File.join("madras-lexicon", "fold-pair"), "madras-lexicon")
    FileUtils.mkdir_p(File.join(@canonical, "tamil"))
    File.write(File.join(@canonical, "tamil", "niti.txt"), "Niti\n#{NITI_LINE}\n")
    File.write(File.join(@canonical, "tamil", "nati.txt"), "Nati\n#{NATI_LINE}\n")
  end

  def teardown
    Nabu::Normalize.fold_version = Nabu::Normalize::FOLD_VERSION
    FileUtils.remove_entry(@root)
  end

  def test_a_full_rebuild_of_an_old_library_runs_its_whole_tail_and_folds_every_file_anew
    rebuilder.run(tail: tail)
    age_library_to_version_one
    Nabu::Normalize.fold_version = Nabu::Normalize::LEGACY_FOLD_VERSION # the opener adopted the old library

    rebuilder(parse_workers: 2).run(tail: tail)

    ledger = Nabu::Store.connect(config.history_path, readonly: true)
    row = ledger[Nabu::Store::RebuildRuns::TABLE].order(:id).last
    refute_nil row[:completed_at], "the run row completes"
    assert_match(/\Averified: /, row[:verdict].to_s)
    planned = JSON.parse(row[:planned_stages])
    assert_equal planned, Nabu::Store::RebuildRuns.done_stages(ledger, row[:id]), "every planned stage recorded done"
    %w[form_tables replay_findings embed_census library_state verify backup lemma_rollups analyze].each do |stage|
      assert_includes planned, stage
    end
    ledger.disconnect

    # The record is read from the catalog and the main index only (the
    # lane files are read ATTACHed to it; the links, lects and form-table
    # files hold no fold-dependent key).
    files = [config.catalog_path, config.fulltext_path]
    files.each do |path|
      db = Sequel.sqlite(path, readonly: true)
      assert_equal Nabu::Normalize::FOLD_VERSION, db.fetch("PRAGMA user_version").single_value,
                   "#{File.basename(path)} records the current fold"
      db.disconnect
    end

    catalog = Nabu::Store.connect(config.catalog_path, readonly: true)
    entries = catalog[:dictionary_entries].select_hash(:headword, :headword_folded)
    assert_equal %w[நதி நீதி], entries.keys.sort
    assert_equal 2, entries.values.uniq.size, "the two headwords are two keys"
    niti = catalog[:passages].where(urn: "urn:nabu:test_adapter:niti:1").get(:text_normalized)
    refute_includes niti, "நதி", "the parse workers did not fold நீதி to நதி"
    assert_equal rollup_rows(catalog), one_statement_rows(catalog), "the rollup is the one statement's"
    refute_empty rollup_rows(catalog)

    fulltext = Nabu::Store.connect_fulltext(config.fulltext_path, readonly: true)
    assert_includes fulltext[:sqlite_master].where(name: "passages_fts").get(:sql), "categories"
    search = Nabu::Query::Search.new(catalog: catalog, fulltext: fulltext)
    assert_equal ["urn:nabu:test_adapter:niti:1"], search.run("நீதி").map(&:urn), "நீதி finds itself alone"
    assert_equal ["urn:nabu:test_adapter:nati:1"], search.run("நதி").map(&:urn)
    fulltext.disconnect
    catalog.disconnect
  end

  # An incremental rebuild writes into the library it finds: on one the
  # previous code built (fold version 1) the rows it replays are folded by
  # the old rules, beside the rows they join, as a sync's are — whatever
  # fold the process started with.
  def test_an_incremental_rebuild_of_an_old_library_folds_its_replays_the_old_way
    rebuilder.run(tail: tail)
    age_library_to_version_one
    File.write(File.join(@canonical, "tamil", "niti.txt"), "Niti\n#{NITI_LINE}\n#{NITI_LINE}\n")

    Nabu::IncrementalRebuild.new(config: config, registry: registry).run

    catalog = Nabu::Store.connect(config.catalog_path, readonly: true)
    assert_equal 1, FOLD.of(catalog), "the library stays the version it was"
    niti = catalog[:passages].where(Sequel.like(:urn, "urn:nabu:test_adapter:niti:%")).select_map(:text_normalized)
    assert_equal 2, niti.size
    assert(niti.all? { |form| form.include?("நதி") }, "the replayed rows carry the old fold: #{niti.inspect}")
    catalog.disconnect
  end

  # A stage that raises stops the run; `rebuild --resume` runs the rest and
  # leaves the library an uninterrupted run leaves.
  RESUME_POINTS = %w[fulltext_index lemma_rollups form_tables analyze verify backup].freeze

  def test_a_run_stopped_in_any_late_stage_resumes_to_the_same_library
    rebuilder.run(tail: tail)
    reference = library_facts
    points = ENV["E2E_RESUME_POINTS"]&.split(",") || RESUME_POINTS
    points.each do |stage|
      failing = [true]
      assert_raises(Nabu::Error, stage) { with_failure(stage, failing) { |t| rebuilder.run(tail: t) } }
      row = last_run_row
      assert_nil row[:completed_at], stage
      assert_match(/failed in #{stage}/, row[:notes].to_s)

      with_failure(stage, [false]) { |t| rebuilder.resume(tail: t) }
      row = last_run_row
      refute_nil row[:completed_at], "#{stage}: the resumed run completes"
      ledger = Nabu::Store.connect(config.history_path, readonly: true)
      assert_equal JSON.parse(row[:planned_stages]), Nabu::Store::RebuildRuns.done_stages(ledger, row[:id]), stage
      ledger.disconnect
      assert_match(/\Averified: /, row[:verdict].to_s, stage)
      assert_equal reference, library_facts, "#{stage}: the resumed library is the uninterrupted one"
    end
  end

  private

  def last_run_row
    ledger = Nabu::Store.connect(config.history_path, readonly: true)
    ledger[Nabu::Store::RebuildRuns::TABLE].order(:id).last
  ensure
    ledger&.disconnect
  end

  # What a rebuilt library answers, ids aside.
  def library_facts
    catalog = Nabu::Store.connect(config.catalog_path, readonly: true)
    fulltext = Nabu::Store.connect_fulltext(config.fulltext_path, readonly: true)
    search = Nabu::Query::Search.new(catalog: catalog, fulltext: fulltext)
    { versions: [catalog, fulltext].map { |db| db.fetch("PRAGMA user_version").single_value },
      passages: catalog[:passages].count, entries: catalog[:dictionary_entries].select_map(:headword_folded).sort,
      rollup: rollup_rows(catalog), rollup_equal: rollup_rows(catalog) == one_statement_rows(catalog),
      niti: search.run("நீதி").map(&:urn), fts: fulltext[:passages_fts].count,
      lemma_rows: fulltext[:passage_lemmas].count, form_index: fulltext.indexes(:passage_lemmas).keys.sort.map(&:to_s) }
  ensure
    catalog&.disconnect
    fulltext&.disconnect
  end

  # Run the block with +stage+ raising while failing.first is true: a tail
  # stage through a wrapped tail, a core stage through its builder.
  def with_failure(stage, failing)
    boom = -> { raise Nabu::Error, "#{stage} boom" if failing.first }
    stages = tail.map do |step|
      next step unless step.key.to_s == stage

      step.with(work: lambda { |context|
        boom.call
        step.work.call(context)
      })
    end
    target = { "fulltext_index" => [Nabu::Store::Indexer, :rebuild!],
               "lemma_rollups" => [Nabu::Store::LemmaRollup, :rebuild!],
               "analyze" => [Nabu::Store, :analyze!] }[stage]
    return yield(stages) unless target

    owner, name = target
    original = owner.method(name)
    owner.define_singleton_method(name) do |*args, **kwargs, &block|
      boom.call
      original.call(*args, **kwargs, &block)
    end
    begin
      yield stages
    ensure
      owner.define_singleton_method(name, original)
    end
  end

  def config
    Nabu::Config.new(canonical_dir: @canonical, db_dir: File.join(@root, "db"), sources_path: @sources_path,
                     config_path: File.join(@root, "config", "nabu.yml"))
  end

  def registry = Nabu::SourceRegistry.load(@sources_path)

  def rebuilder(**) = Nabu::Rebuild.new(config: config, registry: registry, **)

  def tail
    Nabu::Ops::RebuildTail.new(config: config, registry: registry, out: ->(_line) {},
                               verify_seams: { deleted_holders: -> { [] } }).stages(lanes: [])
  end

  def copy_fixture(from, slug)
    FileUtils.mkdir_p(@canonical)
    FileUtils.cp_r(File.join(Nabu::TestSupport.fixtures(from), "."), File.join(@canonical, slug))
  end

  # The library as the previous code left it: no fold record on any file.
  def age_library_to_version_one
    Dir.glob(File.join(config.db_dir, "*.sqlite3")).each do |path|
      db = Sequel.sqlite(path)
      db.run("PRAGMA user_version = 0")
      db.disconnect
    end
  end

  def rollup_rows(catalog)
    columns = Nabu::Store::LemmaRollup.send(:lemma_columns, catalog)
    catalog[:lemma_rollup].all.map { |row| columns.map { |column| row[column] } }.sort_by(&:inspect)
  end

  # The rollup's rows as the one INSERT-SELECT over the whole library
  # writes them (the reference the pieces are cut against), read on a
  # writable handle of its own (the build's temp tables).
  def one_statement_rows(_catalog)
    rollup = Nabu::Store::LemmaRollup
    writable = Nabu::Store.connect(config.catalog_path)
    writable.synchronize do
      rollup.send(:with_dates, writable) do
        writable.run(Sequel.lit("ATTACH DATABASE ? AS #{rollup::FULLTEXT_ALIAS}", config.fulltext_path))
        begin
          columns = rollup.send(:lemma_columns, writable)
          writable.from(rollup.send(:lemma_dataset, writable, nil))
                  .select(*columns).all.map { |row| columns.map { |column| row[column] } }.sort_by(&:inspect)
        ensure
          writable.run("DETACH DATABASE #{rollup::FULLTEXT_ALIAS}")
        end
      end
    end
  ensure
    writable&.disconnect
  end
end
