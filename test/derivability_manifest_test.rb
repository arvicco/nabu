# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "sequel/extensions/migration"

# THE DERIVABILITY LAW's teeth (P71-4, owner-ruled 2026-08-11): every
# table in every store maps to exactly one declared kind, and every
# DERIVED store names the rebuild stage that re-mints it. A new
# migration minting a table WITHOUT a classification here fails the
# suite the day it lands — the moment the law must be answered (this is
# the posture discipline applied to persistence). The ledger's tables
# classify LOCAL-INSTANCE: the file lives at local/history.sqlite3,
# part of the backup's permanent set, never under db/.
class DerivabilityManifestTest < Minitest::Test
  # kind ∈ :derived (db/ — pure f(canonical, config, local); re-minted
  # by the named rebuild stage) | :local_instance (local/ — permanent,
  # backed up, never derived).
  # fulltext.sqlite3 carries no migration track at all — the Indexer
  # mints every table inside a rebuild, so it is derived BY CONSTRUCTION
  # and a new fulltext table cannot land outside a rebuild stage.
  # source_aggregates (migration 054): the O(1) accounting — counts move
  # with the replay's loader deltas and re-derive in SourceStats.derive!;
  # the fulltext columns re-mint right after the rebuild's Indexer.rebuild!.
  MANIFEST = {
    catalog: {
      kind: :derived, stage: "the whole corpus replay + derived lanes",
      tables: %w[
        derivation_stamps dictionaries dictionary_citations dictionary_crossrefs
        date_census dictionary_entries dictionary_reflexes dictionary_senses dictionary_stats document_axes
        century_term_list century_term_sources century_term_words
        century_words passage_strata passage_strata_cells passage_strata_documents passage_strata_stamps
        sign_search sign_search_stamps sign_list_entries han_keys tier_runs tier_runs_stamps
        findspot_texts findspot_texts_stamps
        source_words source_word_stamps word_copy_runs
        document_facets documents enrichments entry_facet_values entry_facets hiero_postings kind_stats language_curve
        language_mix language_names language_records lect_stats lemma_denominators lemma_rollup passage_facet_values
        passage_entities passage_entity_names passage_facets passage_loans passages person_index person_index_names
        person_index_texts
        place_crosswalk place_index
        place_index_names provenance same_sentence_links sign_concordances source_aggregates source_records
        source_stats
        source_stats_languages sources urn_notes work_documents works
      ]
    },
    links: {
      kind: :derived, stage: "links",
      # link_run_chunks (P122-2): a chunked run's resumable cursor — state
      # ABOUT the derived edges, wiped and re-minted with them.
      # link_scope_stamps / link_stage_runs (LinkStamps): the identity each
      # carried scope was mined under, and the stage log driving the
      # self-check cadence — bookkeeping about the edges; losing them costs
      # one full re-mine (no stamp = nothing carried), never data.
      tables: %w[links link_runs link_run_chunks link_scope_stamps link_stage_runs]
    },
    lects: {
      kind: :derived, stage: "lect journal",
      tables: %w[lect_assignments]
    },
    # db/form-tables.sqlite3 (Query::FormTables): define's precompiled
    # Sanskrit and Latin form tables, f(canonical) only, built at the
    # close of both rebuild flavors (Ops::RebuildEntry), never migrated.
    form_tables: {
      kind: :derived, stage: "form tables",
      tables: %w[form_tables_meta lat_lila_forms san_form_lemma]
    },
    ledger: {
      kind: :local_instance, stage: nil,
      # library_states: the dated history of citable library-state ids —
      # each row records the date a state was FIRST seen, which no rebuild
      # can recover. backup_runs: the record of each backup run and whether
      # its copy was verified — operational history like rebuild_runs.
      # run_findings: what each sync found per document (quarantined,
      # withdrawn, collided, held) — a past run's findings, which no rebuild
      # can replay.
      tables: %w[
        runs pins revisions language_notes quarantine_baselines
        source_probes grant_acknowledgments creep_acceptances
        stage_timings rebuild_runs library_states backup_runs run_findings
      ]
    }
  }.freeze

  # FTS5/internal shadow tables the classifications don't enumerate.
  SHADOW = /\A(schema_info|sqlite_\w+|\w+_(config|data|docsize|idx|content|segments|segdir))\z/

  def tables_of(db)
    db.tables.map(&:to_s).grep_v(SHADOW).sort
  end

  def test_every_catalog_table_is_classified
    db = Sequel.sqlite
    Sequel::Migrator.run(db, Nabu::Store::MIGRATIONS_DIR, allow_missing_migration_files: true)
    assert_classified :catalog, tables_of(db)
  ensure
    db&.disconnect
  end

  def test_every_links_table_is_classified
    db = Sequel.sqlite
    Sequel::Migrator.run(db, Nabu::Store::LinksJournal::MIGRATIONS_DIR)
    assert_classified :links, tables_of(db)
  ensure
    db&.disconnect
  end

  def test_every_lects_table_is_classified
    db = Sequel.sqlite
    Sequel::Migrator.run(db, Nabu::Store::LectJournal::MIGRATIONS_DIR)
    assert_classified :lects, tables_of(db)
  ensure
    db&.disconnect
  end

  def test_every_form_tables_table_is_classified
    Dir.mktmpdir do |dir|
      canonical = File.join(dir, "canonical")
      { File.join(Nabu::TestSupport.fixtures("nabu-data"), "san", "form-lemma", "form-lemma.csv") =>
          File.join(canonical, "nabu-data", "san", "form-lemma", "form-lemma.csv"),
        File.join(Nabu::TestSupport.fixtures("lila"), "rdf", "lemmaBank.ttl") =>
          File.join(canonical, "lila", "rdf", "lemmaBank.ttl") }.each do |from, to|
        FileUtils.mkdir_p(File.dirname(to))
        FileUtils.cp(from, to)
      end
      path = File.join(dir, Nabu::Query::FormTables::FILENAME)
      Nabu::Query::FormTables.ensure!(path: path, canonical_dir: canonical)
      Nabu::Query::FormTables.with_db(path) { |db| assert_classified :form_tables, tables_of(db) }
    end
  end

  def test_every_ledger_table_is_classified
    db = Sequel.sqlite
    Sequel::Migrator.run(db, Nabu::Store::Ledger::MIGRATIONS_DIR)
    assert_classified :ledger, tables_of(db)
  ensure
    db&.disconnect
  end

  # Every DERIVED store's stage really exists in the full rebuild — a
  # derived store without a rebuild stage is a bug, not a posture. (A
  # grep pin, honest about being one: the stage strings are the
  # progress-reporter names rebuild.rb declares.)
  def test_every_derived_store_names_a_live_rebuild_stage
    rebuild_src = File.read(File.expand_path("../lib/nabu/rebuild.rb", __dir__))
    # Label-only matches: the announcements grew an eta argument (P78-r2),
    # and this pin cares that the stage EXISTS, not how it is called.
    assert_includes rebuild_src, 'plan.stage("links"'
    assert_includes rebuild_src, 'plan.stage("lect journal"'
    # The catalog's "stage" is the replay itself + its derived lanes.
    assert_includes rebuild_src, "progress&.stage(entry.slug"
    # The form tables are a tail stage of both flavors, through the
    # rebuild entry (kept out of rebuild.rb, whose every edit dirties each
    # source stamp).
    tail_src = File.read(File.expand_path("../lib/nabu/ops/rebuild_tail.rb", __dir__))
    assert_includes tail_src, 'tail.stage("form tables", key: :form_tables, group: :projection)'
    assert_includes tail_src, "RebuildEntry.form_tables!(config: @config)"
    admin_src = File.read(File.expand_path("../lib/nabu/cli/admin.rb", __dir__))
    assert_equal 2, admin_src.scan("Nabu::Ops::RebuildTail.new(").size, "both flavors run the tail"
  end

  private

  def assert_classified(store, actual)
    declared = MANIFEST.fetch(store).fetch(:tables).sort
    unclassified = actual - declared
    vanished = declared - actual
    assert_empty unclassified,
                 "#{store}: UNCLASSIFIED table(s) #{unclassified.join(', ')} — a new table must " \
                 "declare its kind in this manifest the day it lands (the derivability law)"
    assert_empty vanished,
                 "#{store}: manifest lists #{vanished.join(', ')} but the migrations mint no such " \
                 "table — prune the manifest"
  end
end
