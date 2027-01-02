# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# Ops::BuilderRefresh (P104): the standalone corpus-wide builder pass —
# timeline, facet, kind — over a LIVE catalog, in rebuild's own order
# and with rebuild's own arguments. Exists because rebuilds are
# owner-fired inter-phase steps (owner rule 2026-09-26): a phase whose
# changes are builder-side (facet_map/kind_map rules, timeline lanes)
# refreshes projections through THIS seam, never by firing a rebuild.
class BuilderRefreshTest < Minitest::Test
  include StoreTestDB

  # Shipped config maps + an EMPTY canonical tree: the projections under
  # test are catalog-side (facet_map/kind rules over metadata_json); the
  # canonical-backed walks (KR-Catalog, nabu-places, hiero cone) are the
  # rebuild suite's business and only cost minutes here.
  HybridConfig = Struct.new(:config_dir, :canonical_dir, :fulltext_path, keyword_init: true) do
    # The local shelves resolve beside the empty canonical tree (the
    # silver-date replay asks for local-dates).
    def source_workdir(slug) = File.join(canonical_dir, "shelves", slug)
    def artifact_scripts_path = File.join(config_dir, "artifact_scripts.yml")
    # The lect lanes: the registry resolves from canonical_dir/nabu-lects
    # (absent in most tests — the feature-off posture), the overrides and
    # the shelf-grain date-band rules from the shipped config.
    def lect_overrides_paths = [File.join(config_dir, "lect_overrides.yml")]
    def lect_facet_rules_paths = [File.join(config_dir, "lect_facet_rules.yml")]
    def lects_journal_path = File.join(canonical_dir, "lects.sqlite3")
    # The precompiled form tables (Query::FormTables) beside the catalog.
    def form_tables_path = File.join(canonical_dir, "form-tables.sqlite3")
  end

  # No fulltext file: the lemma rollup honestly stays empty, the
  # catalog-only rollups (language mix/curve) still project.
  def hybrid_config(dir)
    HybridConfig.new(config_dir: File.expand_path("../../config", __dir__),
                     canonical_dir: dir, fulltext_path: File.join(dir, "fulltext.sqlite3"))
  end

  def setup
    @catalog = store_test_db
    @source = Nabu::Store::Source.create(
      slug: "seal", name: "SEAL", adapter_class: "X", license: "x",
      license_class: "attribution", upstream_url: "x", enabled: true
    )
    @doc = Nabu::Store::Document.create(
      source_id: @source.id, urn: "urn:nabu:seal:1", title: "t",
      language: "akk", canonical_path: "x", content_sha256: "0" * 64,
      metadata_json: JSON.generate("genre" => "hymn", "period" => "Old Babylonian",
                                   "collection" => "CDLI", "provenance" => "Nippur")
    )
  end

  def test_refresh_runs_all_three_builders_and_reports
    # A REAL reporter, not nil: builder tick calls must honor the
    # ProgressReporter arity contract (the first live run caught a
    # one-string tick that nil-progress tests let through).
    reporter = Nabu::ProgressReporter.new(on_stage: ->(_l, _e = nil) {},
                                          on_load_tick: ->(_p, _e) {})
    summary = Dir.mktmpdir do |dir|
      Nabu::Ops::BuilderRefresh.run(catalog: @catalog, config: hybrid_config(dir),
                                    progress: reporter)
    end
    facets = @catalog[:document_facets].where(document_id: @doc.id).select_map(:facet)
    assert_includes facets, "genre", "the facet_map projection ran"
    assert_operator summary.facets.rows, :>=, 1
    refute_nil summary.timeline
    refute_nil summary.kinds
    refute_nil summary.passage_facets, "the passage-grain facet lane rides the refresh"
    refute_nil summary.entry_facets, "the dictionary-entry facet lane rides the refresh"
    refute_nil summary.entities, "the inline-entity index rides the refresh"
  end

  # Every builder's wall time lands in the ledger's stage_timings (kind
  # "builders", scope "corpus"), with the pass's total, so the next
  # refresh can be priced from the last one.
  def test_refresh_records_each_builders_duration_in_the_ledger
    ledger = ledger_test_db
    ticks = (0..100).map { |i| i * 2.0 }.each
    Dir.mktmpdir do |dir|
      Nabu::Ops::BuilderRefresh.run(catalog: @catalog, config: hybrid_config(dir), ledger: ledger,
                                    clock: -> { ticks.next })
    end
    rows = ledger[:stage_timings].where(kind: "builders", scope: "corpus").order(:id).all
    stages = rows.map { |row| row[:stage] }
    assert_equal Nabu::Ops::BuilderRefresh::STAGES + ["total"], stages
    rows.reject { |row| row[:stage] == "total" }.each { |row| assert_in_delta 2.0, row[:seconds] }
    total = Nabu::Store::StageTimings.last(ledger, kind: "builders", scope: "corpus", stage: "total")
    assert_in_delta 2.0 * Nabu::Ops::BuilderRefresh::STAGES.size, total[:seconds]
    lemma = Nabu::Store::StageTimings.last(ledger, kind: "builders", scope: "corpus", stage: "lemma rollups")
    refute_nil lemma, "the longest builder is priced on its own"
  end

  # The form tables behind define's Sanskrit and Latin fallbacks ride the
  # pass: built when their canonical files moved, kept when fresh.
  def test_refresh_builds_the_form_tables_from_the_canonical_files
    Dir.mktmpdir do |dir|
      lila = File.join(dir, "lila", "rdf", "lemmaBank.ttl")
      FileUtils.mkdir_p(File.dirname(lila))
      FileUtils.cp(File.join(Nabu::TestSupport.fixtures("lila"), "rdf", "lemmaBank.ttl"), lila)
      config = hybrid_config(dir)
      summary = Nabu::Ops::BuilderRefresh.run(catalog: @catalog, config: config)
      assert_equal :built, summary.form_tables["lat"][:state]
      assert_equal :no_source, summary.form_tables["san"][:state], "no nabu-data tree, nothing to build"
      assert_equal :fresh, Nabu::Query::FormTables.status("lat", path: config.form_tables_path, canonical_dir: dir)
      again = Nabu::Ops::BuilderRefresh.run(catalog: @catalog, config: config)
      assert_equal :fresh, again.form_tables["lat"][:state], "a fresh lane is kept, not rebuilt"
    end
  end

  # The inline-entity index re-projects over the shipped roster
  # (config/entity_index.yml lists perseus-greek).
  def test_refresh_projects_the_entity_index
    perseus = Nabu::Store::Source.create(slug: "perseus-greek", name: "Perseus", adapter_class: "X", license: "x",
                                         license_class: "attribution", upstream_url: "x", enabled: true)
    doc = Nabu::Store::Document.create(source_id: perseus.id, urn: "urn:cts:greekLit:tlg0016.tlg001.perseus-grc2",
                                       title: "t", language: "grc", canonical_path: "x", content_sha256: "2" * 64)
    Nabu::Store::Passage.create(document_id: doc.id, urn: "#{doc.urn}:1.1", sequence: 1, language: "grc",
                                text: "t", text_normalized: "t", content_sha_raw: "x", revision: 1,
                                annotations_json: JSON.generate("entities" => [{ "type" => "place",
                                                                                 "text" => "Hellas",
                                                                                 "key" => "tgn,1000074" }]))
    summary = Dir.mktmpdir do |dir|
      Nabu::Ops::BuilderRefresh.run(catalog: @catalog, config: hybrid_config(dir))
    end
    assert_equal 1, summary.entities.rows
    assert_equal [%w[place Hellas]], @catalog[:passage_entity_names].select_map(%i[type text])
  end

  # The loans posting re-projects over its roster (coptic-scriptorium).
  def test_refresh_projects_the_loan_index
    coptic = Nabu::Store::Source.create(slug: "coptic-scriptorium", name: "Coptic", adapter_class: "X",
                                        license: "x", license_class: "attribution", upstream_url: "x",
                                        enabled: true)
    doc = Nabu::Store::Document.create(source_id: coptic.id, urn: "urn:nabu:coptic-scriptorium:ap.1",
                                       title: "t", language: "cop", canonical_path: "x", content_sha256: "3" * 64)
    Nabu::Store::Passage.create(document_id: doc.id, urn: "#{doc.urn}:1", sequence: 1, language: "cop",
                                text: "t", text_normalized: "t", content_sha_raw: "x", revision: 1,
                                annotations_json: JSON.generate("loans" => { "grc" => 2 }))
    summary = Dir.mktmpdir do |dir|
      Nabu::Ops::BuilderRefresh.run(catalog: @catalog, config: hybrid_config(dir))
    end
    assert_equal 1, summary.loans.rows
    assert_equal [["grc", 2]], @catalog[:passage_loans].select_map(%i[code tokens])
  end

  # The passage-grain lane re-projects under the shipped passage_fields
  # (sillok's subject classes) like the document lane does.
  def test_refresh_projects_passage_facets
    sillok = Nabu::Store::Source.create(slug: "sillok", name: "Sillok", adapter_class: "X", license: "x",
                                        license_class: "attribution", upstream_url: "x", enabled: true)
    doc = Nabu::Store::Document.create(source_id: sillok.id, urn: "urn:nabu:sillok:waa_001", title: "t",
                                       language: "lzh", canonical_path: "x", content_sha256: "1" * 64)
    Nabu::Store::Passage.create(document_id: doc.id, urn: "urn:nabu:sillok:waa_001:1", sequence: 1,
                                language: "lzh", text: "t", text_normalized: "t", content_sha_raw: "x",
                                revision: 1, annotations_json: JSON.generate("subject_classes" => ["인물(人物)"]))
    summary = Dir.mktmpdir do |dir|
      Nabu::Ops::BuilderRefresh.run(catalog: @catalog, config: hybrid_config(dir))
    end
    assert_equal 1, summary.passage_facets.rows
    assert_equal [%w[subject 인물(人物)]], @catalog[:passage_facet_values].select_map(%i[facet value])
  end

  # The dictionary-entry lane re-projects under the shipped entry_fields
  # (JMdict's domain labels) the same way.
  def test_refresh_projects_entry_facets
    edrdg = Nabu::Store::Source.create(slug: "edrdg", name: "EDRDG", adapter_class: "X", license: "x",
                                       license_class: "attribution", upstream_url: "x", enabled: true)
    jmdict = Nabu::Store::Dictionary.create(source_id: edrdg.id, slug: "jmdict", title: "JMdict", language: "jpn")
    Nabu::Store::DictionaryEntry.create(dictionary_id: jmdict.id, urn: "urn:nabu:dict:jmdict:1", entry_id: "1",
                                        key_raw: "1", headword: "仏", headword_folded: "仏", body: "b",
                                        content_sha256: "x", annotations_json: JSON.generate("field" => ["Buddhism"]))
    summary = Dir.mktmpdir do |dir|
      Nabu::Ops::BuilderRefresh.run(catalog: @catalog, config: hybrid_config(dir))
    end
    assert_equal 1, summary.entry_facets.rows
    assert_equal [%w[domain Buddhism]], @catalog[:entry_facet_values].select_map(%i[facet value])
  end

  # P121-2: the lemma attestation rollups ride the refresh (last, after
  # the timeline they bucket by).
  def test_refresh_rebuilds_the_lemma_rollups
    Nabu::Store::Passage.create(document_id: @doc.id, urn: "urn:nabu:seal:1:1", sequence: 1,
                                language: "akk", text: "t", text_normalized: "t", content_sha_raw: "x")
    summary = Dir.mktmpdir { |dir| Nabu::Ops::BuilderRefresh.run(catalog: @catalog, config: hybrid_config(dir)) }
    assert_equal 1, summary.lemma_rollups.mix_rows
    assert_equal 0, summary.lemma_rollups.lemma_rows, "no fulltext file: the honest empty lemma rollup"
    assert_equal "akk", @catalog[:language_mix].where(document_id: @doc.id).get(:languages)
  end

  # The gold and silver lemma totals ride the refresh: re-summed from the
  # live index's frequency table (a fulltext that lacks them is filled).
  def test_refresh_rederives_the_lemma_totals
    Nabu::Store::Passage.create(document_id: @doc.id, urn: "urn:nabu:seal:1:1", sequence: 1, language: "akk",
                                text: "t", text_normalized: "t", content_sha_raw: "x",
                                annotations_json: JSON.generate("tokens" => [{ "lemma" => "šarru", "form" => "t" }]))
    Dir.mktmpdir do |dir|
      config = hybrid_config(dir)
      assert_nil Nabu::Ops::BuilderRefresh.run(catalog: @catalog, config: config).lemma_totals,
                 "no fulltext file: nothing to sum"
      fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: fulltext, lemma_tiers: {})
      fulltext.drop_table(Nabu::Store::LemmaFrequencies::TOTALS_TABLE)
      fulltext.disconnect

      assert_equal 1, Nabu::Ops::BuilderRefresh.run(catalog: @catalog, config: config).lemma_totals
      fulltext = Nabu::Store.connect_fulltext(config.fulltext_path, readonly: true)
      assert_equal [["akk", "gold", 1]],
                   fulltext[Nabu::Store::LemmaFrequencies::TOTALS_TABLE].select_map(%i[language tier passage_count])
      fulltext.disconnect
    end
  end

  # The artifact-script lane rides the refresh (the replay-hole fix,
  # 2026-10-13): the timeline builder drops EVERY axis row, and before
  # this the refresh never re-derived the artifact-script rows — only a
  # full rebuild restored them. The shipped config maps elephantine's
  # phn documents to the Phoenician artifact script.
  def test_refresh_rederives_the_artifact_script_lane
    source = Nabu::Store::Source.create(
      slug: "elephantine", name: "Elephantine", adapter_class: "X", license: "x",
      license_class: "open", upstream_url: "x", enabled: true
    )
    doc = Nabu::Store::Document.create(
      source_id: source.id, urn: "urn:nabu:elephantine:1", title: "t",
      language: "phn", canonical_path: "x", content_sha256: "1" * 64
    )
    Dir.mktmpdir { |dir| Nabu::Ops::BuilderRefresh.run(catalog: @catalog, config: hybrid_config(dir)) }
    row = @catalog[:document_axes].where(document_id: doc.id, axis_source: "artifact-script").first
    refute_nil row, "the refresh must re-derive the artifact-script axis lane the timeline drop removed"
  end

  # P122-1: the timeline builder drops every axis row — an ARMED
  # silver-date shelf re-projects behind it; an unarmed one stays out.
  def test_refresh_replays_the_armed_silver_date_lane
    Dir.mktmpdir do |dir|
      config = hybrid_config(dir)
      shelf = Nabu::DateShelf.new(dir: config.source_workdir(Nabu::DateShelf::SLUG))
      shelf.append_batch!(records: [Nabu::DateShelf::Record.new(
        urn: "urn:nabu:seal:1", not_before: -1800, not_after: -1700, basis: "model",
        estimator: "chronos", estimator_version: "0.3", confidence: nil, note: nil, generated_at: nil
      )])
      silver = -> { @catalog[:document_axes].where(axis_source: Nabu::Store::SilverDates::AXIS_SOURCE).count }

      Nabu::Ops::BuilderRefresh.run(catalog: @catalog, config: config)
      assert_equal 0, silver.call, "an unarmed shelf never reaches the timeline"

      shelf.arm!
      2.times { Nabu::Ops::BuilderRefresh.run(catalog: @catalog, config: config) }
      assert_equal 1, silver.call, "the armed lane survives the timeline's drop, once"
    end
  end

  # P152: an ARMED silver-meter shelf re-projects in the builder pass
  # (idempotently); an unarmed one stays out of the meter layer.
  def test_refresh_replays_the_armed_silver_meter_lane
    source = Nabu::Store::Source.create(slug: "v", name: "V", adapter_class: "X", license: "x",
                                        license_class: "open", upstream_url: "x", enabled: true)
    doc = Nabu::Store::Document.create(source_id: source.id, urn: "urn:nabu:v:1", language: "lat",
                                       canonical_path: "x", content_sha256: "3" * 64)
    Nabu::Store::Passage.create(document_id: doc.id, urn: "urn:nabu:v:1:1", sequence: 0, language: "lat",
                                text: "arma", text_normalized: "arma", content_sha_raw: "s1", revision: 1,
                                withdrawn: false)
    Dir.mktmpdir do |dir|
      config = hybrid_config(dir)
      shelf = Nabu::MeterShelf.new(dir: config.source_workdir(Nabu::MeterShelf::SLUG))
      shelf.append_batch!(records: [Nabu::MeterShelf::Record.new(
        kind: "passage", urn: "urn:nabu:v:1:1", language: "lat", content_sha256: "s1", status: "scanned",
        meter: "hexameter", feet: "DDSSD", quantities: "-uu-uu-----uu--", word_pattern: "x", basis: "unique",
        scanner: "nabu-scan", scanner_version: "nabu-scan/1"
      )])
      silver = -> { @catalog[:enrichments].where(model: Nabu::Store::SilverMeter::MODEL).count }

      Nabu::Ops::BuilderRefresh.run(catalog: @catalog, config: config)
      assert_equal 0, silver.call, "an unarmed shelf never reaches the meter layer"

      shelf.arm!
      2.times { Nabu::Ops::BuilderRefresh.run(catalog: @catalog, config: config) }
      assert_equal 1, silver.call, "the armed lane projects once, idempotently"
    end
  end

  # The AES ← AED title join rides the refresh beside the derge titles
  # (a cross-source post-load pass: f(canonical/aed + loaded aes rows)).
  def test_refresh_titles_aes_documents_from_the_aed_headers
    source = Nabu::Store::Source.create(
      slug: "aes", name: "AES", adapter_class: "X", license: "x",
      license_class: "attribution", upstream_url: "x", enabled: true
    )
    doc = Nabu::Store::Document.create(
      source_id: source.id, urn: "urn:nabu:aes:bbawarchive:26BP5JT5RZEDHDDU2R5TMUBD24",
      language: "egy", canonical_path: "x", content_sha256: "2" * 64
    )
    summary = Dir.mktmpdir do |dir|
      File.symlink(File.join(Nabu::TestSupport::FIXTURES_ROOT, "aes", "aed"), File.join(dir, "aed"))
      Nabu::Ops::BuilderRefresh.run(catalog: @catalog, config: hybrid_config(dir))
    end
    assert_equal "pBerlin P 21002 verso (99 E)", @catalog[:documents].where(id: doc.id).get(:title)
    assert_equal 1, summary.aes_titles.titled
  end

  # The honkoku <- NDL catalog join runs FIRST, so the same refresh
  # projects the record it writes: author/subject facets + a dated row.
  def test_refresh_joins_the_ndl_catalog_record_before_projecting_it
    source = Nabu::Store::Source.create(
      slug: "honkoku", name: "honkoku", adapter_class: "X", license: "x",
      license_class: "attribution", upstream_url: "x", enabled: true
    )
    doc = Nabu::Store::Document.create(
      source_id: source.id, urn: "urn:nabu:honkoku:p:m", language: "jpn", canonical_path: "x",
      content_sha256: "3" * 64,
      metadata_json: JSON.generate("manifest" => "https://dl.ndl.go.jp/api/iiif/2532153/manifest.json")
    )
    summary = Dir.mktmpdir do |dir|
      File.symlink(File.join(Nabu::TestSupport::FIXTURES_ROOT, "ndl-kotenseki"), File.join(dir, "ndl-kotenseki"))
      Nabu::Ops::BuilderRefresh.run(catalog: @catalog, config: hybrid_config(dir))
    end
    assert_equal 1, summary.honkoku_ndl.joined
    assert_equal %w[倭玉篇 辞書],
                 @catalog[:document_facets].where(document_id: doc.id,
                                                  facet: "subject").order(:value).select_map(:value)
    assert_equal [1605, 1605], @catalog[:document_axes].where(document_id: doc.id).get(%i[not_before not_after])
  end

  # The dictionary-group census rides the refresh WITH the shelf grain:
  # the shipped leme rule stages an English shelf by its lexicon_year
  # (1604 → en:early) and stamps the provenance on the census row.
  def test_refresh_stages_dated_dictionary_shelves
    leme = Nabu::Store::Source.create(slug: "leme", name: "LEME", adapter_class: "X", license: "x",
                                      license_class: "attribution", upstream_url: "x", enabled: true)
    cawdrey = Nabu::Store::Dictionary.create(source_id: leme.id, slug: "leme-99467", title: "Cawdrey",
                                             language: "en")
    Nabu::Store::DictionaryEntry.create(dictionary_id: cawdrey.id, urn: "urn:nabu:dict:leme-99467:1", entry_id: "1",
                                        key_raw: "1", headword: "abandon", headword_folded: "abandon", body: "b",
                                        content_sha256: "x", annotations_json: JSON.generate("lexicon_year" => "1604"))
    Dir.mktmpdir do |dir|
      FileUtils.cp_r(Nabu::TestSupport.fixtures("nabu-lects"), File.join(dir, "nabu-lects"))
      Nabu::Ops::BuilderRefresh.run(catalog: @catalog, config: hybrid_config(dir))
    end
    row = @catalog[:dictionary_stats].first(slug: "leme-99467")
    assert_equal %w[en:early rule:date-band], row.values_at(:lect, :lect_basis)
    assert_equal "dated 1604..1604 (lexicon_year)", row[:lect_note]
  end

  def test_refresh_is_reprojection_not_accretion
    Dir.mktmpdir do |dir|
      config = hybrid_config(dir)
      Nabu::Ops::BuilderRefresh.run(catalog: @catalog, config: config)
      first = @catalog[:document_facets].count
      Nabu::Ops::BuilderRefresh.run(catalog: @catalog, config: config)
      assert_equal first, @catalog[:document_facets].count, "re-running never accretes"
    end
  end

  # A stage that could not write is named, so the rake task exits non-zero.
  def test_failures_name_the_stages_that_did_not_write
    summary = Dir.mktmpdir { |dir| Nabu::Ops::BuilderRefresh.run(catalog: @catalog, config: hybrid_config(dir)) }
    lines = Nabu::Ops::BuilderRefresh.failures(summary)
    assert_equal 2, lines.size, "no index file: the frequent-word table and the source words are not built"
    assert_match(/century terms NOT BUILT/, lines.first)
    assert_match(/source words NOT BUILT — the full-text index/, lines.last)
    strata = summary.passage_strata.with(unwritten: %w[seal])
    assert_match(/left stale, the catalogue stayed locked: seal/,
                 Nabu::Ops::BuilderRefresh.failures(summary.with(passage_strata: strata)).last)
  end

  # A full rebuild leaves no builder to run after it: every `rake
  # builders:` task is covered by rebuild stages, or named outside the
  # rebuild with its reason. A new builders: task in neither fails here.
  def test_every_builders_task_is_a_rebuild_stage_or_named_outside_it
    tasks = builders_tasks
    refute_empty tasks
    coverage = Nabu::Ops::BuilderRefresh::REBUILD_COVERAGE
    outside = Nabu::Ops::BuilderRefresh::OUTSIDE_REBUILD
    uncovered = tasks - coverage.keys - outside.keys
    assert_empty uncovered, "builders: task(s) no rebuild stage covers — add the stage, or name the task in " \
                            "OUTSIDE_REBUILD with its reason: #{uncovered.join(', ')}"
    assert_empty (coverage.keys | outside.keys) - tasks, "an entry names a builders: task that no longer exists"
    stages = Nabu::RebuildProfile::CORPUS_STAGE_LABELS.keys.map(&:to_s) + [Nabu::Rebuild::INDEX_STAGE.to_s]
    coverage.each do |task, covered_by|
      refute_empty covered_by, task
      assert_empty covered_by - stages, "builders:#{task} names stages the full rebuild does not run"
    end
    outside.each_value { |reason| refute_empty reason.to_s.strip }
    assert_empty Nabu::Ops::BuilderRefresh::STAGES.map { |label| label.tr(" ", "_") } - stages -
                 %w[lemma_totals],
                 "every builders:refresh stage is a stage of the full rebuild (lemma totals: inside the index)"
  end

  # The prepared reader tables a sync leaves behind are named, each with
  # what it lags, and one call refreshes exactly those (`rake
  # builders:behind`): no builder name to remember after a load.
  def test_behind_names_the_prepared_tables_a_load_left_behind_and_refreshes_them
    Nabu::Store::PassageStrata.rebuild!(catalog: @catalog)
    Nabu::Store::FindspotTexts.rebuild!(catalog: @catalog)
    # (no index file here: the century terms and the tier runs stay unbuilt)
    baseline = Nabu::Ops::BuilderRefresh.behind(catalog: @catalog).map(&:table)
    refute_includes baseline, "passage strata"
    refute_includes baseline, "findspot texts"

    Nabu::Store::PassageStrata.source_changed!(@catalog, @source.id)
    Nabu::Store::FindspotTexts.source_changed!(@catalog, @source.id)
    behind = Nabu::Ops::BuilderRefresh.behind(catalog: @catalog).reject { |item| baseline.include?(item.table) }
    assert_equal ["passage strata", "findspot texts"], behind.map(&:table)
    assert_match(/1 source changed since the build: seal/, behind.first.detail)

    refreshed = Nabu::Ops::BuilderRefresh.refresh_behind!(catalog: @catalog, behind: behind,
                                                          fulltext_path: File.join(Dir.tmpdir, "absent.sqlite3"))
    assert_equal ["passage strata", "findspot texts"], refreshed.map(&:first)
    assert_equal baseline, Nabu::Ops::BuilderRefresh.behind(catalog: @catalog).map(&:table)
  end

  # The end of a changing sync: the seconds-cheap tables are refreshed,
  # the costly ones stay behind and the status line names them.
  def test_a_sync_refreshes_the_cheap_tables_and_the_status_line_names_the_costly_ones
    Nabu::Store::PassageStrata.rebuild!(catalog: @catalog)
    Nabu::Store::FindspotTexts.rebuild!(catalog: @catalog)
    assert_nil Nabu::Ops::BuilderRefresh.behind_line(@catalog)

    Nabu::Store::PassageStrata.source_changed!(@catalog, @source.id)
    Nabu::Store::FindspotTexts.source_changed!(@catalog, @source.id)
    done = Nabu::Ops::BuilderRefresh.refresh_cheap!(catalog: @catalog,
                                                    fulltext_path: File.join(Dir.tmpdir, "absent.sqlite3"))
    assert_includes done, "findspot texts"
    assert_equal "prepared tables behind the library: passage strata (1 source) — `bundle exec rake " \
                 "builders:behind` refreshes them (readers meanwhile read those sources live, slower)",
                 Nabu::Ops::BuilderRefresh.behind_line(@catalog)
  end

  # The century terms are stamped with each source's century words, so
  # the words are named behind whenever the terms are, and always
  # re-counted first.
  def test_century_words_read_behind_and_run_before_the_century_terms
    behind = Nabu::Ops::BuilderRefresh.behind(catalog: @catalog)
    words = behind.find { |item| item.table == "century words" }
    refute_nil words, "an unbuilt century words table is behind"
    assert_equal "not built", words.detail

    order = []
    words_rebuild = Nabu::Store::CenturyWords.method(:rebuild!)
    terms_rebuild = Nabu::Store::CenturyTermWords.method(:rebuild!)
    Nabu::Store::CenturyWords.define_singleton_method(:rebuild!) { |**| order << "century words" }
    Nabu::Store::CenturyTermWords.define_singleton_method(:rebuild!) { |**| order << "century terms" }
    terms_only = [Nabu::Ops::BuilderRefresh::Behind.new(table: "century terms", detail: "1 source changed")]
    refreshed = Nabu::Ops::BuilderRefresh.refresh_behind!(catalog: @catalog, behind: terms_only, fulltext_path: nil)
    assert_equal ["century words", "century terms"], order, "the words first, though only the terms read behind"
    assert_equal ["century words", "century terms"], refreshed.map(&:first)
  ensure
    Nabu::Store::CenturyWords.define_singleton_method(:rebuild!, words_rebuild) if words_rebuild
    Nabu::Store::CenturyTermWords.define_singleton_method(:rebuild!, terms_rebuild) if terms_rebuild
  end

  # The form tables' own staleness test joins the behind check, and the
  # refresh rebuilds them.
  def test_stale_form_tables_read_behind_and_the_refresh_rebuilds_them
    Dir.mktmpdir do |dir|
      lila = File.join(dir, "lila", "rdf", "lemmaBank.ttl")
      FileUtils.mkdir_p(File.dirname(lila))
      FileUtils.cp(File.join(Nabu::TestSupport.fixtures("lila"), "rdf", "lemmaBank.ttl"), lila)
      config = hybrid_config(dir)
      forms = Nabu::Ops::BuilderRefresh.behind(catalog: @catalog, config: config).find { |i| i.table == "form tables" }
      refute_nil forms
      assert_match(/\blat unbuilt\b/, forms.detail)
      assert_match(/form tables \(lat unbuilt\)/, Nabu::Ops::BuilderRefresh.behind_line(@catalog, config: config))

      Nabu::Ops::BuilderRefresh.refresh_behind!(catalog: @catalog, behind: [forms], fulltext_path: nil, config: config)
      assert_nil(Nabu::Ops::BuilderRefresh.behind(catalog: @catalog, config: config)
                                          .find { |item| item.table == "form tables" })
    end
  end

  def test_an_unbuilt_table_reads_behind
    behind = Nabu::Ops::BuilderRefresh.behind(catalog: @catalog)
    assert_includes behind.map(&:table), "passage strata"
    assert_includes behind.map(&:table), "tier runs"
  end

  private

  # The task names declared inside the Rakefile's `namespace :builders`.
  def builders_tasks
    require "prism"
    root = Prism.parse(File.read(File.expand_path("../../Rakefile", __dir__))).value
    namespace = find_call(root) { |call| call.name == :namespace && symbol_arg(call) == :builders }
    calls = []
    collect = lambda do |node|
      calls << symbol_arg(node).to_s if node.is_a?(Prism::CallNode) && node.name == :task && node.receiver.nil?
      node.compact_child_nodes.each { |child| collect.call(child) }
    end
    collect.call(namespace.block)
    calls
  end

  def find_call(node, &match)
    return node if node.is_a?(Prism::CallNode) && match.call(node)

    node.compact_child_nodes.each do |child|
      found = find_call(child, &match)
      return found if found
    end
    nil
  end

  def symbol_arg(call)
    arg = call.arguments&.arguments&.first
    arg.is_a?(Prism::SymbolNode) ? arg.unescaped.to_sym : nil
  end
end
