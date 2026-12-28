# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "yaml"
require "nabu/ops/reconstruction/verify"

# `nabu reconstruct verify`: the probe battery against the published
# census — census diff, per-source presence, one FTS canary per live
# source, and the MCP tools' data homes on disk. In-memory catalog +
# fulltext built by the real Indexer; a temp tree for the homes.
class ReconstructionVerifyTest < Minitest::Test
  include StoreTestDB

  Verify = Nabu::Ops::Reconstruction::Verify

  def entry(slug, wired: true)
    Nabu::SourceRegistry::Entry.new(slug: slug, adapter_class_name: "TestAdapter", wired: wired,
                                    sync_policy: "manual")
  end

  def setup
    @catalog = store_test_db
    @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
    @tmp = Dir.mktmpdir("nabu-reconstruct-verify")
    @registry = Nabu::SourceRegistry.new([entry("greek"), entry("chinese"), entry("empty"), entry("dict"),
                                          entry("offline", wired: false)])
    load_source("greek", [["urn:g:1", "grc", ["μῆνιν ἄειδε θεὰ Πηληϊάδεω Ἀχιλῆος οὐλομένην, ἣ μυρί᾽ Ἀχαιοῖς",
                                              "short"]]])
    load_source("chinese", [["urn:c:1", "lzh", ["天地玄黃宇宙洪荒日月盈昃辰宿列張寒來暑往秋收冬藏閏餘成歲律呂調陽雲騰致雨露結為霜金生麗水玉出崑岡劍號巨闕珠稱夜光"]]])
    Nabu::Store::Source.create(slug: "empty", name: "Empty", adapter_class: "TestAdapter", license_class: "open")
    dict = Nabu::Store::Source.create(slug: "dict", name: "Dict", adapter_class: "TestAdapter",
                                      license_class: "open")
    @catalog[:dictionaries].insert(source_id: dict.id, slug: "dict-lex", title: "Lex", language: "grc")
    Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
  end

  def teardown
    @fulltext.disconnect
    FileUtils.remove_entry(@tmp)
  end

  def load_source(slug, documents)
    source = Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: "TestAdapter", license_class: "open")
    docs = documents.map do |urn, language, texts|
      doc = Nabu::Document.new(urn: urn, title: urn, language: language, canonical_path: "#{urn}.xml")
      texts.each_with_index do |text, i|
        doc << Nabu::Passage.new(urn: "#{urn}:#{i}", sequence: i, language: language, text: text,
                                 text_normalized: Nabu::Normalize.search_form(text, language: language))
      end
      doc
    end
    Nabu::Store::Loader.new(db: @catalog, source: source).load(docs)
  end

  def write_census(documents:, passages:, language_codes:, live_sources:)
    path = File.join(@tmp, "census.yml")
    File.write(path, YAML.dump("documents" => documents, "passages" => passages,
                               "language_codes" => language_codes, "live_sources" => live_sources))
    path
  end

  def verify(census_path: write_census(documents: 2, passages: 3, language_codes: 2, live_sources: 4),
             capabilities: { "capabilities" => {}, "layers" => {} }, homes: nil)
    Verify.new(registry: @registry, catalog: @catalog, fulltext: @fulltext, census_path: census_path,
               capabilities: capabilities, tools: { "nabu_search" => {} },
               homes: homes || Verify::Homes.new(project_root: @tmp, db_dir: File.join(@tmp, "db"),
                                                 local_dir: File.join(@tmp, "local"),
                                                 canonical_dir: File.join(@tmp, "canonical")))
  end

  def test_the_census_diff_matches_and_never_fails_unstrict
    result = verify.run

    assert_equal([["documents", 2, 2], ["passages", 3, 3], ["language_codes", 2, 2], ["live_sources", 4, 4]],
                 result.census.map { |row| [row.name, row.committed, row.live] })
    refute(result.census.any?(&:drift?))
  end

  def test_census_drift_is_reported_and_strict_fails_on_it
    result = verify(census_path: write_census(documents: 5, passages: 3, language_codes: 2,
                                              live_sources: 4)).run
    drifted = result.census.select(&:drift?)
    assert_equal ["documents"], drifted.map(&:name)
    assert_equal(-3, drifted.first.delta)
    refute result.failed?(strict: false), "drift is expected when the library moved — report, not fail"
    assert result.failed?(strict: true)
    assert_match(/documents\s+5\s+2\s+DRIFT -3/, Verify.render(result))
  end

  def test_a_missing_census_file_is_an_honest_hint
    result = verify(census_path: File.join(@tmp, "absent.yml")).run
    assert_nil result.census.first.committed
    assert_match(/no committed census/, Verify.render(result))
  end

  def test_presence_lists_live_sources_holding_nothing
    result = verify.run
    assert_equal ["empty"], result.missing_sources, "dict holds entries; offline is unwired"
  end

  def test_fts_canaries_hit_for_indexed_sources_including_cjk
    canaries = verify.run.canaries.to_h { |canary| [canary.slug, canary.status] }
    assert_equal :hit, canaries["greek"]
    assert_equal :hit, canaries["chinese"], "a spaceless run probes as a prefix term"
    assert_equal :no_documents, canaries["empty"]
  end

  def test_a_broken_index_slice_is_a_reported_miss
    greek = @catalog[:passages].where(urn: "urn:g:1:0").get(:id)
    @fulltext[:passages_fts].where(Sequel.lit("rowid") => greek).delete

    result = verify.run
    assert_equal ["greek"], result.canaries.select { |canary| canary.status == :miss }.map(&:slug)
    assert result.failed?(strict: true)
    refute result.failed?(strict: false)
    assert_match(/canary MISS.*greek/m, Verify.render(result))
  end

  def test_no_fulltext_index_is_a_whole_battery_miss_not_a_crash
    result = Verify.new(registry: @registry, catalog: @catalog, fulltext: nil,
                        census_path: write_census(documents: 2, passages: 3, language_codes: 2, live_sources: 4),
                        capabilities: { "capabilities" => {}, "layers" => {} }, tools: {},
                        homes: nil).run
    assert(result.canaries.all? { |canary| %i[no_index no_documents].include?(canary.status) })
  end

  def test_home_parsing_expands_placeholders_and_the_slash_shorthand
    assert_equal ["canonical/", []], Verify::Homes.parse("canonical/<slug>/")
    assert_equal ["db/catalog.sqlite3", %w[dictionaries dictionary_entries dictionary_citations entry_facets]],
                 Verify::Homes.parse("db/catalog.sqlite3 (dictionaries, dictionary_entries/citations, entry_facets)")
  end

  def test_a_source_of_passageless_documents_is_named_not_probed
    source = Nabu::Store::Source.create(slug: "meta", name: "Meta", adapter_class: "TestAdapter",
                                        license_class: "open")
    Nabu::Store::Document.create(source_id: source.id, urn: "urn:m:1", title: "m", language: "grc",
                                 content_sha256: "x", revision: 1, withdrawn: false)
    @registry = Nabu::SourceRegistry.new([entry("meta")])

    result = verify.run
    assert_equal [:no_passages], result.canaries.map(&:status)
    assert_match(/documents without passages: meta/, Verify.render(result))
  end

  def test_capability_homes_check_files_and_tables_per_mcp_tool
    FileUtils.mkdir_p(File.join(@tmp, "db"))
    db_path = File.join(@tmp, "db", "catalog.sqlite3")
    db = Sequel.sqlite(db_path)
    db.create_table(:documents) { primary_key :id }
    db.disconnect
    FileUtils.mkdir_p(File.join(@tmp, "canonical"))
    capabilities = {
      "capabilities" => { "search" => { "surfaces" => { "mcp" => ["nabu_search"] },
                                        "layers" => %w[catalog canonical shelf] } },
      "layers" => {
        "catalog" => { "home" => "db/catalog.sqlite3 (documents, passages)" },
        "canonical" => { "home" => "canonical/<slug>/" },
        "shelf" => { "home" => "local/shelves/local-notes/" }
      }
    }
    result = verify(capabilities: capabilities).run
    assert_equal({ "nabu_search" => ["catalog: db/catalog.sqlite3 lacks table passages",
                                     "shelf: local/shelves/local-notes/ absent"] },
                 result.capability_gaps)
    assert result.failed?(strict: true)
  end

  # --- against: the reference box's private manifest -------------------

  def phrase_of(urn)
    Verify.phrase(@catalog[:passages].first(urn: urn)[:text_search])
  end

  def manifest_source(transport, documents, passages, canary_urn = nil, phrase: nil)
    row = { "transport" => transport, "documents" => documents, "passages" => passages }
    row["canary"] = { "urn" => canary_urn, "phrase" => phrase || phrase_of(canary_urn) } if canary_urn
    row
  end

  def manifest(sources = nil)
    sources ||= { "greek" => manifest_source("carried", 1, 2, "urn:g:1:0"),
                  "chinese" => manifest_source("resynced", 1, 1, "urn:c:1:0"),
                  "empty" => manifest_source("carried", 0, 0),
                  "dict" => manifest_source("carried", 0, 0) }
    { "schema" => 1, "reference" => { "commit" => "abc1234def", "as_of" => "2026-11-10" },
      "census" => { "documents" => 2, "passages" => 3, "language_codes" => 2, "live_sources" => 4 },
      "sources" => sources, "trees" => [] }
  end

  def against(manifest_hash = manifest)
    Verify.new(registry: @registry, catalog: @catalog, fulltext: @fulltext, census_path: nil,
               capabilities: { "capabilities" => {}, "layers" => {} }, tools: { "nabu_search" => {} },
               homes: nil, against: manifest_hash).run
  end

  # A home that is a DIRECTORY may carry a parenthesised description
  # ("local/reuse/<build>/ (manifest + gram-hash shards)"): the words in
  # the parentheses are table names only when the home is a database
  # file. Read as tables, the check opened the directory as SQLite and
  # the export died writing its record.
  def test_a_directory_home_with_a_parenthesised_note_is_never_opened_as_a_database
    FileUtils.mkdir_p(File.join(@tmp, "local", "reuse"))
    capabilities = { "layers" => { "reuse" => { "home" => "local/reuse/<build>/ (manifest + gram-hash shards)" },
                                   "gone" => { "home" => "local/absent/<build>/ (notes)" } } }
    homes = Verify::Homes.new(project_root: @tmp, db_dir: File.join(@tmp, "db"),
                              local_dir: File.join(@tmp, "local"), canonical_dir: File.join(@tmp, "canonical"))

    assert_nil Verify.layer_gap(capabilities, homes, "reuse", {})
    assert_match(/absent/, Verify.layer_gap(capabilities, homes, "gone", {}))
  end

  # A capability home absent on BOTH boxes is parity, not failure: the
  # reference records its own absent layers, and strict fails only on a
  # gap the reference did not share — otherwise a box that perfectly
  # reproduces a reference which never ran an enrichment could never go
  # strict-green.
  def test_a_capability_gap_shared_with_the_reference_is_parity_not_failure
    capabilities = { "capabilities" => { "search" => { "surfaces" => { "mcp" => ["nabu_search"] },
                                                       "layers" => %w[shelf] } },
                     "layers" => { "shelf" => { "home" => "local/shelves/local-notes/" } } }
    homes = Verify::Homes.new(project_root: @tmp, db_dir: File.join(@tmp, "db"),
                              local_dir: File.join(@tmp, "local"), canonical_dir: File.join(@tmp, "canonical"))
    run = lambda do |manifest_hash|
      Verify.new(registry: @registry, catalog: @catalog, fulltext: @fulltext, census_path: nil,
                 capabilities: capabilities, tools: { "nabu_search" => {} }, homes: homes,
                 against: manifest_hash).run
    end

    shared = run.call(manifest.merge("capability_homes" => { "absent" => ["shelf"] }))
    refute shared.failed?(strict: true), "a gap the reference shares is parity"
    assert_empty shared.capability_gaps
    assert_match(/absent on the reference too/, Verify.render(shared))

    unshared = run.call(manifest)
    assert unshared.failed?(strict: true), "a gap the reference did not share stays failure-class"
    refute_empty unshared.capability_gaps
  end

  def test_against_an_exact_carried_reference_passes_strict
    result = against
    assert_equal({ "greek" => :exact, "chinese" => :exact, "empty" => :exact, "dict" => :exact },
                 result.source_rows.to_h { |row| [row.slug, row.status] })
    assert_equal({ "greek" => :hit, "chinese" => :hit }, result.canaries.to_h { |c| [c.slug, c.status] })
    refute result.failed?(strict: true)
    card = Verify.render(result)
    assert_match(/against reference abc1234def \(as of 2026-11-10\)/, card)
    assert_match(/documents\s+2\s+2\s+=/, card, "the census diffs the manifest's census")
    assert_match(/summary: 0 failure-class finding\(s\).*0 expected drift\(s\)/, card)
  end

  def test_a_carried_count_mismatch_is_failure_class
    result = against(manifest("greek" => manifest_source("carried", 1, 5, "urn:g:1:0")))
    row = result.source_rows.first
    assert_equal :mismatch, row.status
    assert row.failure?
    refute result.failed?(strict: false)
    assert result.failed?(strict: true)
    assert_match(/greek\s+carried\s+documents 1 → 1 =, passages 5 → 2 MISMATCH -3/, Verify.render(result))
  end

  # Growth since the stamp is upstream moving — drift, never a failure (a
  # shortfall is judged by the 2% line, below).
  def test_resynced_drift_passes_strict_and_renders_the_delta
    result = against(manifest("greek" => manifest_source("resynced", 1, 1, "urn:g:1:0"),
                              "chinese" => manifest_source("resynced", 1, 1, "urn:c:1:0")))
    assert_equal :drift, result.source_rows.first.status
    refute result.failed?(strict: true), "upstream moved since the stamp — expected, never a strict failure"
    card = Verify.render(result)
    assert_match(/greek\s+resynced\s+documents 1 → 1 =, passages 1 → 2 drift \+1/, card)
    assert_match(/summary: 0 failure-class finding\(s\).*1 expected drift\(s\)/, card)
  end

  def test_canaries_resolve_the_urn_to_the_targets_own_passage
    # The chinese phrase does occur in the index — but on another passage.
    # Pinned to greek's own passage id, it must miss.
    result = against(manifest("greek" => manifest_source("carried", 1, 2, "urn:g:1:0",
                                                         phrase: phrase_of("urn:c:1:0"))))
    canary = result.canaries.first
    assert_equal :miss, canary.status
    assert result.failed?(strict: true), "a carried canary miss is failure-class"
    assert_match(/canary MISS \(carried — failure\): greek urn:g:1:0/, Verify.render(result))
  end

  def test_canaries_probe_by_the_targets_rowid_not_the_references
    @catalog[:passages].where(urn: "urn:g:1:0").update(id: 9001)
    @fulltext[:passages_fts].delete
    Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
    manifest_hash = manifest("greek" => manifest_source("carried", 1, 2, "urn:g:1:0").tap do |row|
      row["canary"]["id"] = 1 # a reference box's rowid travelling along is never trusted
    end)
    assert_equal :hit, against(manifest_hash).canaries.first.status
  end

  def test_an_absent_urn_is_its_own_status
    result = against(manifest("greek" => manifest_source("carried", 1, 2).merge(
      "canary" => { "urn" => "urn:g:gone", "phrase" => "\"a b c d\"" }
    )))
    assert_equal :absent, result.canaries.first.status
    assert result.failed?(strict: true)
    assert_match(/canary ABSENT \(carried — failure\): greek urn:g:gone/, Verify.render(result))
  end

  # A resynced canary whose reference phrase misses is re-probed with the
  # passage's OWN text here: found, the text changed upstream (drift);
  # not found, the source is loaded but not searchable (failure).
  def test_a_resynced_canary_whose_text_moved_upstream_is_drift
    result = against(manifest("chinese" => manifest_source("resynced", 1, 1, "urn:c:1:0",
                                                           phrase: phrase_of("urn:g:1:0"))))
    assert_equal :moved, result.canaries.first.status
    refute result.failed?(strict: true)
    card = Verify.render(result)
    assert_match(/canary MOVED \(resynced — drift\): chinese urn:c:1:0/, card)
    assert_match(/summary: 0 failure-class finding\(s\).*1 expected drift\(s\)/, card)
  end

  def unindex(urn)
    @fulltext[:passages_fts].where(Sequel.lit("rowid") => @catalog[:passages].where(urn: urn).get(:id)).delete
  end

  def test_a_resynced_source_loaded_but_not_searchable_fails
    unindex("urn:c:1:0")
    result = against(manifest("chinese" => manifest_source("resynced", 1, 1, "urn:c:1:0")))

    assert_equal :miss, result.canaries.first.status
    assert result.failed?(strict: true), "loaded but not searchable fails whatever the transport"
    card = Verify.render(result)
    assert_match(/FAIL chinese: loaded but not searchable — the catalog holds its passages \(canary urn:c:1:0\), /,
                 card)
  end

  def test_a_resynced_canary_urn_gone_upstream_falls_back_to_this_boxs_own_sample
    gone = manifest_source("resynced", 1, 1).merge("canary" => { "urn" => "urn:c:gone", "phrase" => "\"x\"" })

    moved = against(manifest("chinese" => gone))
    assert_equal :absent, moved.canaries.first.status
    refute moved.failed?(strict: true), "the urn moved upstream, but the source is searchable"

    unindex("urn:c:1:0")
    unsearchable = against(manifest("chinese" => gone))
    assert_equal :miss, unsearchable.canaries.first.status
    assert unsearchable.failed?(strict: true)
  end

  # --- how strict the check of re-synced sources is ------------------------

  def set_counts(slug, documents:, passages:)
    id = @catalog[:sources].where(slug: slug).get(:id)
    @catalog[Nabu::Store::SourceStats::TABLE].where(source_id: id)
                                             .update(live_documents: documents, live_passages: passages)
  end

  def test_a_resynced_source_within_the_two_percent_line_passes_with_a_stated_note
    set_counts("greek", documents: 981, passages: 2000)
    result = against(manifest("greek" => manifest_source("resynced", 1000, 2000, "urn:g:1:0")))

    row = result.source_rows.first
    assert_equal :drift, row.status
    refute result.failed?(strict: true)
    assert_match(/note greek: 1\.9% short of the reference — documents 981 of 1,000 \(19 fewer\); within the 2% line/,
                 Verify.render(result))
  end

  def test_a_resynced_source_past_the_two_percent_line_fails_in_plain_words
    set_counts("greek", documents: 979, passages: 2000)
    result = against(manifest("greek" => manifest_source("resynced", 1000, 2000, "urn:g:1:0")))

    assert_equal :short, result.source_rows.first.status
    assert result.failed?(strict: true)
    assert_match(/FAIL greek: 2\.1% short of the reference — documents 979 of 1,000 \(21 fewer\); the line is 2%/,
                 Verify.render(result))
  end

  def test_the_line_reads_passages_too_and_growth_is_never_short
    set_counts("greek", documents: 1000, passages: 1900)
    assert_equal :short, against(manifest("greek" => manifest_source("resynced", 1000, 2000))).source_rows.first.status

    set_counts("greek", documents: 1500, passages: 2500)
    assert_equal :drift, against(manifest("greek" => manifest_source("resynced", 1000, 2000))).source_rows.first.status
  end

  def pinned_row(documents, passages, sha)
    manifest_source("resynced", documents, passages, "urn:g:1:0").merge("pins" => { ".zip-fetch.json" => sha })
  end

  def against_pins(manifest_hash, pins)
    Verify.new(registry: @registry, catalog: @catalog, fulltext: @fulltext, census_path: nil,
               capabilities: { "capabilities" => {}, "layers" => {} }, tools: {}, homes: nil,
               against: manifest_hash, pins: ->(_slug) { pins }).run
  end

  def test_a_pinned_download_must_match_its_sha_exactly
    same = against_pins(manifest("greek" => pinned_row(1, 2, "a" * 64)), { ".zip-fetch.json" => "a" * 64 })
    assert_equal :exact, same.source_rows.first.status

    other = against_pins(manifest("greek" => pinned_row(1, 2, "a" * 64)), { ".zip-fetch.json" => "b" * 64 })
    assert_equal :pin_mismatch, other.source_rows.first.status
    assert other.failed?(strict: true)
    assert_match(/FAIL greek: pinned download differs — \.zip-fetch\.json sha256 a{12} on the reference, b{12} here/,
                 Verify.render(other))

    gone = against_pins(manifest("greek" => pinned_row(1, 2, "a" * 64)), {})
    assert_equal :pin_mismatch, gone.source_rows.first.status
    assert_match(/\.zip-fetch\.json sha256 aaaaaaaaaaaa on the reference, absent here/, Verify.render(gone))
  end

  def test_a_pinned_source_takes_no_count_tolerance
    set_counts("greek", documents: 999, passages: 2000)
    result = against_pins(manifest("greek" => pinned_row(1000, 2000, "a" * 64)), { ".zip-fetch.json" => "a" * 64 })

    assert_equal :mismatch, result.source_rows.first.status, "the same pinned bytes parse to the same counts"
    assert result.failed?(strict: true)
  end

  def test_missing_sources_fail_and_new_sources_inform
    result = against(manifest("greek" => manifest_source("carried", 1, 2, "urn:g:1:0"),
                              "vanished" => manifest_source("resynced", 4, 9, "urn:v:1:0", phrase: "\"x\"")))
    assert_equal :missing, result.source_rows.find { |row| row.slug == "vanished" }.status
    assert_equal %w[chinese dict empty], result.new_sources.sort
    assert_equal ["greek"], result.canaries.map(&:slug), "a missing source probes no canary"
    assert result.failed?(strict: true), "a missing source fails even when resynced"
    card = Verify.render(result)
    assert_match(/vanished\s+resynced\s+missing/, card)
    assert_match(/new since the reference: chinese, dict, empty/, card)
  end

  # A source the reference recorded holding NOTHING (registered, never
  # loaded there) and absent here is a faithful copy, not a miss — the
  # owner's drill ended in 453 such false failures. A source the
  # reference held documents for stays a failure when absent here.
  def test_a_source_empty_in_the_reference_and_absent_here_is_no_finding
    faithful = against(manifest("greek" => manifest_source("carried", 1, 2, "urn:g:1:0"),
                                "never-synced" => manifest_source("resynced", 0, 0)))
    row = faithful.source_rows.find { |r| r.slug == "never-synced" }
    assert_equal :empty, row.status
    refute row.failure?
    refute faithful.failed?(strict: true), "a faithful copy of a reference with an empty source passes strict"
    card = Verify.render(faithful)
    assert_match(/1 exact, .* 0 missing, 1 empty in the reference \(nothing to compare\)/, card)
    refute_match(/never-synced/, card, "an empty reference row is counted, never listed")
    refute_match(/FAIL/, card)
    assert_match(/summary: 0 failure-class finding\(s\)/, card)

    held = against(manifest("held-there" => manifest_source("resynced", 3, 7, "urn:h:1:0", phrase: "\"x\""),
                            "never-synced" => manifest_source("resynced", 0, 0)))
    assert_equal :missing, held.source_rows.find { |r| r.slug == "held-there" }.status
    assert held.failed?(strict: true), "the reference held documents; this box holds none"
    assert_match(/FAIL held-there: missing — the reference held it/, Verify.render(held))
  end

  def test_against_mode_does_not_fail_strict_on_census_drift_or_empty_presence
    hash = manifest
    hash["census"]["documents"] = 99
    result = against(hash)
    assert(result.census.any?(&:drift?))
    assert_equal ["empty"], result.missing_sources
    refute result.failed?(strict: true)
  end

  # --- the whole holding: non-public sources, modules, crawls -------------

  def test_reference_slugs_cover_non_public_sources_and_modules
    registry = Nabu::SourceRegistry.new(
      [entry("greek"), entry("offline", wired: false),
       Nabu::SourceRegistry::Entry.new(slug: "gated", adapter_class_name: "TestAdapter", wired: true,
                                       sync_policy: "manual", availability: "blocked"),
       Nabu::SourceRegistry::Entry.new(slug: "lects", adapter_class_name: "TestAdapter", wired: true,
                                       sync_policy: "manual", kind: "module")]
    )

    assert_equal %w[gated greek lects], Verify.reference_slugs(registry)
  end

  def test_a_non_public_live_source_absent_from_the_reference_is_new
    @registry = Nabu::SourceRegistry.new(
      @registry.each_source.to_a +
        [Nabu::SourceRegistry::Entry.new(slug: "gated", adapter_class_name: "TestAdapter", wired: true,
                                         sync_policy: "manual", availability: "blocked")]
    )

    assert_includes against.new_sources, "gated"
  end

  def module_homes
    Verify::Homes.new(project_root: @tmp, db_dir: File.join(@tmp, "db"), local_dir: File.join(@tmp, "local"),
                      canonical_dir: File.join(@tmp, "canonical"))
  end

  def against_with(manifest_hash, homes: nil, held_count: ->(_slug) {})
    Verify.new(registry: @registry, catalog: @catalog, fulltext: @fulltext, census_path: nil,
               capabilities: { "capabilities" => {}, "layers" => {} }, tools: {}, homes: homes,
               against: manifest_hash, held_count: held_count).run
  end

  # A module holds no documents: its arrival is its canonical tree, read
  # back through its seam. An absent tree is a missing module.
  def test_a_module_row_is_present_only_with_its_canonical_tree
    @registry = Nabu::SourceRegistry.new(
      @registry.each_source.to_a +
        [Nabu::SourceRegistry::Entry.new(slug: "lects", adapter_class_name: "TestAdapter", wired: true,
                                         sync_policy: "manual", kind: "module")]
    )
    Nabu::Store::Source.create(slug: "lects", name: "Lects", adapter_class: "TestAdapter", license_class: "open")
    hash = manifest("lects" => manifest_source("resynced", 0, 0).merge("kind" => "module"))
    hash["reference"]["as_of"] = Verify::TREE_MARK_SINCE # a record that marks module trees

    result = against_with(hash, homes: module_homes)
    assert_equal :missing, result.source_rows.first.status, "no canonical/lects here"
    assert result.failed?(strict: true)

    FileUtils.mkdir_p(File.join(@tmp, "canonical", "lects"))
    File.write(File.join(@tmp, "canonical", "lects", "lects.yml"), "x")
    assert_equal :exact, against_with(hash, homes: module_homes).source_rows.first.status
  end

  # A module whose tree the reference itself lacked (`tree: false`) is
  # empty in the reference, not a miss; a row without the key (an older
  # record) is judged as held.
  def test_a_module_the_reference_held_no_tree_of_is_empty_not_missing
    hash = manifest("lects" => manifest_source("resynced", 0, 0).merge("kind" => "module", "tree" => false))

    result = against_with(hash, homes: module_homes)
    assert_equal :empty, result.source_rows.first.status
    refute result.failed?(strict: true)
  end

  # A record written before module rows carried the tree mark cannot say
  # whether the sender held the tree: a module absent here is then not
  # recorded either way — stated as a note naming the sync, never a miss.
  # A record written since the mark keeps judging the unmarked row as held.
  def test_a_module_row_of_a_record_older_than_the_tree_mark_is_unrecorded_not_missing
    @registry = Nabu::SourceRegistry.new(
      @registry.each_source.to_a +
        [Nabu::SourceRegistry::Entry.new(slug: "lects", adapter_class_name: "TestAdapter", wired: true,
                                         sync_policy: "manual", kind: "module")]
    )
    Nabu::Store::Source.create(slug: "lects", name: "Lects", adapter_class: "TestAdapter", license_class: "open")
    older = manifest("lects" => manifest_source("resynced", 0, 0).merge("kind" => "module"))
    older["reference"]["as_of"] = "2026-12-09"

    result = against_with(older, homes: module_homes)
    row = result.source_rows.first
    assert_equal :unrecorded, row.status
    refute result.failed?(strict: true), "an unrecorded tree is never a failure"
    assert_includes result.notes.join("\n"),
                    "lects: a module the reference's record (as of 2026-12-09) does not mark as held or not"
    assert_match(%r{sync it here: bin/nabu sync lects}, result.notes.join("\n"))

    newer = older.merge("reference" => older["reference"].merge("as_of" => "2026-12-20"))
    assert_equal :missing, against_with(newer, homes: module_homes).source_rows.first.status
  end

  # A crawl source loads only after its crawl ends, so the reference's
  # loaded count is not what its tree holds: the manifest records HELD,
  # and the receiver compares its own held count after its rebuild.
  def test_a_crawl_row_compares_held_not_loaded
    hash = manifest("greek" => manifest_source("carried", 9, 9).merge("held" => 5))

    exact = against_with(hash, held_count: ->(slug) { slug == "greek" ? 5 : nil })
    assert_equal :exact, exact.source_rows.first.status, "loaded counts differ by construction; held matches"
    refute exact.failed?(strict: true)
    assert_match(/greek\s+carried\s+held 5 → 5 =; loaded documents 9 → 1/, Verify.render(exact))

    short = against_with(hash, held_count: ->(_slug) { 4 })
    assert_equal :mismatch, short.source_rows.first.status
    assert short.failed?(strict: true)
    assert_match(/held 5 → 4 MISMATCH -1/, Verify.render(short))

    unknown = against_with(hash)
    assert_equal :unknown, unknown.source_rows.first.status, "no crawl lanes to count here — never a pass"
  end

  # --- a scope: the receiver took part of the reference ----------------------

  def scoped(manifest_hash, text)
    Verify.new(registry: @registry, catalog: @catalog, fulltext: @fulltext, census_path: nil,
               capabilities: { "capabilities" => { "search" => { "surfaces" => { "mcp" => ["nabu_search"] },
                                                                 "layers" => %w[shelf] } },
                               "layers" => { "shelf" => { "home" => "local/shelves/local-notes/" } } },
               tools: { "nabu_search" => {} }, homes: module_homes, against: manifest_hash,
               scope: Nabu::Ops::Reconstruction::Scope.parse(text, registry: @registry)).run
  end

  def partial_reference
    hash = manifest("greek" => manifest_source("carried", 1, 2, "urn:g:1:0"),
                    "vanished" => manifest_source("resynced", 4, 9, "urn:v:1:0", phrase: "\"x\""),
                    "elsewhere" => manifest_source("carried", 7, 7))
    hash["census"]["documents"] = 99
    hash["trees"] = [{ "path" => "canonical/greek", "kind" => "crawls", "source" => "greek",
                       "bytes" => 1, "files" => 1, "sha256" => "a" * 64 },
                     { "path" => "canonical/elsewhere", "kind" => "manual", "source" => "elsewhere",
                       "bytes" => 1, "files" => 1, "sha256" => "b" * 64 }]
    hash
  end

  def test_a_scoped_verify_of_a_correct_partial_receiver_reads_correct
    unscoped = against_with(partial_reference, homes: module_homes)
    assert unscoped.failed?(strict: true), "unscoped, the sources it did not take read missing"

    result = scoped(partial_reference, "greek")
    assert_equal ["greek"], result.source_rows.map(&:slug)
    refute result.failed?(strict: true), "judged on what it took, never on what it did not"
    assert_empty result.new_sources
    assert_empty result.capability_gaps, "library-wide homes are not compared under a scope"
    card = Verify.render(result)
    assert_match(/scope greek: 1 of 3 reference source\(s\)/, card)
    assert_match(/census: not compared under a scope/, card)
    assert_match(/capability homes: not compared under a scope/, card)
  end

  # A box that took one source is counted on that source: the presence
  # line never names the whole registry's live sources.
  def test_a_scoped_presence_line_counts_the_scope
    card = Verify.render(scoped(partial_reference, "greek"))

    assert_match(/^presence: 1 live source\(s\) in the scope; 0 hold nothing$/, card)
    refute_match(/presence: #{@registry.each_source.count} live sources/, card)
  end

  def test_a_path_class_scope_takes_the_sources_carried_as_that_class
    result = scoped(partial_reference, "crawls")
    assert_equal ["greek"], result.source_rows.map(&:slug)
  end

  def test_a_scoped_verify_still_fails_inside_its_scope
    set_counts("greek", documents: 1, passages: 1)
    result = scoped(partial_reference, "greek")
    assert result.failed?(strict: true)
    assert_match(/FAIL greek: carried — counts must match the reference exactly: documents 1 → 1, passages 2 → 1/,
                 Verify.render(result))
  end

  def test_manifest_loading_rejects_other_schemas
    path = File.join(@tmp, "manifest.yml")
    File.write(path, YAML.dump(manifest.merge("schema" => 2)))
    error = assert_raises(Verify::ManifestError) { Verify.load_manifest(path) }
    assert_match(/schema 2.*expects schema 1/, error.message)

    File.write(path, YAML.dump(manifest))
    assert_equal "abc1234def", Verify.load_manifest(path).dig("reference", "commit")
    assert_raises(Verify::ManifestError) { Verify.load_manifest(File.join(@tmp, "absent.yml")) }
  end
end
