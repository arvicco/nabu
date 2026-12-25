# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# Nabu::LemmaEnrich (P84-1) — the silver-lemma enricher runner: censuses
# the uncovered slice, keeps ONE model worker alive (Shell.duplex against
# the venv's stanza worker; here the protocol-identical fake), and lands
# batches on the local-lemmas shelf through the sanctioned gateway with a
# campaign checkpoint per flush. The model is never run in tests — the
# fake worker speaks the exact protocol (the enricher-stub rule).
class LemmaEnrichTest < Minitest::Test
  include StoreTestDB

  FAKE_WORKER = File.expand_path("fixtures/lemma/fake_worker.rb", __dir__)

  def setup
    @catalog = store_test_db
    @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
    @source = Nabu::Store::Source.create(
      slug: "edr", name: "EDR", adapter_class: "TestAdapter", license_class: "open"
    )
    @doc = Nabu::Store::Document.create(
      source_id: @source.id, urn: "urn:d:1", title: "t", language: "lat",
      content_sha256: "x", revision: 1, withdrawn: false
    )
    @tmpdir = Dir.mktmpdir("nabu-lemma-enrich")
    @shelf = Nabu::LemmaShelf.new(dir: File.join(@tmpdir, "local-lemmas"))
  end

  def teardown
    @fulltext.disconnect
    FileUtils.remove_entry(@tmpdir)
  end

  def make_passage(urn:, text:, sequence:, language: "lat", annotations: nil)
    Nabu::Store::Passage.create(
      document_id: @doc.id, urn: urn, sequence: sequence, language: language,
      text: text, text_normalized: text, content_sha_raw: "x", revision: 1,
      annotations_json: annotations ? JSON.generate(annotations) : "{}"
    )
  end

  def enricher(**)
    Nabu::LemmaEnrich.new(
      catalog: @catalog, fulltext: @fulltext, shelf: @shelf, language: "lat",
      worker_argv: [RbConfig.ruby, FAKE_WORKER], **
    )
  end

  def shelf_records
    records = []
    @shelf.each_record(language: "lat") { |r| records << r }
    records
  end

  def test_run_shelves_uncovered_passages_with_worker_provenance
    make_passage(urn: "urn:d:1:1", text: "In fronte pedes", sequence: 0)
    make_passage(urn: "urn:d:1:2", text: "", sequence: 1) # empty: nothing to lemmatize
    Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)

    result = enricher.run!
    assert_equal 1, result.processed
    assert_equal 1, result.skipped_empty
    records = shelf_records
    assert_equal 1, records.size
    record = records.first
    assert_equal "urn:d:1:1", record.urn
    assert_equal "edr", record.source
    assert_equal "fake", record.model, "provenance comes from the worker's ready line"
    assert_equal "0.0.1", record.model_version
    assert_equal "la:fake_toy", record.package
    assert_equal [%w[In in X], %w[fronte fronte X], %w[pedes peda X]],
                 record.tokens
  end

  def test_run_skips_lemma_covered_and_already_shelved_passages
    make_passage(urn: "urn:d:1:1", text: "covered text", sequence: 0,
                 annotations: { "tokens" => [{ "lemma" => "covered", "form" => "covered" }] })
    make_passage(urn: "urn:d:1:2", text: "shelved text", sequence: 1)
    make_passage(urn: "urn:d:1:3", text: "fresh text", sequence: 2)
    Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
    @shelf.append_batch!(language: "lat", records: [
                           Nabu::LemmaShelf::Record.new(
                             urn: "urn:d:1:2", language: "lat", source: "edr", model: "fake",
                             model_version: "0.0.1", package: "la:fake_toy",
                             tokens: [%w[shelved shelved X]], generated_at: "2026-08-27T00:00:00Z"
                           )
                         ])

    result = enricher.run!
    assert_equal 1, result.processed
    assert_equal 1, result.skipped_covered
    assert_equal 1, result.skipped_shelved
    assert_equal %w[urn:d:1:2 urn:d:1:3], shelf_records.map(&:urn).sort
  end

  # The v1 lemma shape (a stored urn column) is retired: the coverage
  # gate keys passages by id only, and a pre-v2 index refuses loudly with
  # the rebuild hint instead of silently keying by urn.
  def test_a_v1_lemma_table_refuses_with_the_rebuild_hint
    make_passage(urn: "urn:d:1:1", text: "covered text", sequence: 0,
                 annotations: { "tokens" => [{ "lemma" => "covered", "form" => "covered" }] })
    Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
    LegacyLemmaTable.widen!(@fulltext, @catalog)

    error = assert_raises(Nabu::Store::Indexer::LegacyLemmaShape) { enricher.census }
    assert_match(/predates the v2 lemma shape.*full rebuild/, error.message)
  end

  def test_run_flushes_shards_and_checkpoints_monotonically
    ids = (0..4).map { |i| make_passage(urn: "urn:d:1:#{i + 1}", text: "verba #{i}", sequence: i).id }
    Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)

    enricher(shard_size: 2, batch_size: 2).run!
    assert_equal 3, @shelf.shard_paths("lat").size, "5 records at shard_size 2 = 3 shards"
    state = @shelf.state(language: "lat")
    assert_equal ids.max, state["checkpoint_passage_id"],
                 "the checkpoint covers every considered passage"
  end

  def test_resume_starts_after_the_checkpoint
    make_passage(urn: "urn:d:1:1", text: "prima", sequence: 0)
    later = make_passage(urn: "urn:d:1:2", text: "secunda", sequence: 1)
    Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
    @shelf.write_state!(language: "lat",
                        payload: { "state_schema" => 1, "checkpoint_passage_id" => later.id - 1 })

    result = enricher.run!
    assert_equal 1, result.processed
    assert_equal %w[urn:d:1:2], shelf_records.map(&:urn),
                 "passages at or before the checkpoint are not re-sent to the model"
  end

  def test_worker_error_aborts_the_campaign_resumably
    make_passage(urn: "urn:d:1:1", text: "salva", sequence: 0)
    make_passage(urn: "urn:d:1:2", text: "BOOM", sequence: 1)
    Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)

    error = assert_raises(Nabu::Error) { enricher(shard_size: 1, batch_size: 1).run! }
    assert_match(/FakeError/, error.message)
    assert_equal %w[urn:d:1:1], shelf_records.map(&:urn),
                 "work flushed before the abort stays shelved — the crash loses nothing flushed"
  end

  def test_limit_bounds_the_smoke_run
    3.times { |i| make_passage(urn: "urn:d:1:#{i + 1}", text: "verba #{i}", sequence: i) }
    Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)

    result = enricher(limit: 2).run!
    assert_equal 2, result.processed
    assert_equal 2, shelf_records.size
  end

  def test_census_counts_the_uncovered_slice
    make_passage(urn: "urn:d:1:1", text: "covered", sequence: 0,
                 annotations: { "tokens" => [{ "lemma" => "covered", "form" => "covered" }] })
    make_passage(urn: "urn:d:1:2", text: "fresh", sequence: 1)
    Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)

    census = enricher.census
    assert_equal 2, census.total
    assert_equal 1, census.covered
    assert_equal 1, census.uncovered
  end

  def test_language_aliases_resolve
    assert_equal "lat", Nabu::LemmaEnrich.resolve_language("la")
    assert_equal "lat", Nabu::LemmaEnrich.resolve_language("lat")
    error = assert_raises(Nabu::Error) { Nabu::LemmaEnrich.resolve_language("klingon") }
    assert_match(/lat/, error.message, "the refusal names what IS supported")
  end

  # -- the recorded-shape fixture (real stanza 1.14.0 output) ---------------

  # A replay worker: prints the RECORDED ready + response lines (real
  # la:ittb output, see fixtures/lemma/README.md), then drains stdin — so
  # the runner's protocol parsing is exercised against the exact bytes the
  # real worker emits.
  def test_parses_the_recorded_real_worker_shapes
    make_passage(urn: "urn:d:1:1", text: "In fronte pedes VI in agro pedes X", sequence: 0)
    make_passage(urn: "urn:d:1:2", text: "Dis Manibus sacrum", sequence: 1)
    Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)

    replay = [RbConfig.ruby, "-e",
              "STDOUT.sync = true; ARGV.each { |f| print File.read(f) }; $stdin.each_line { nil }",
              File.expand_path("fixtures/lemma/worker_ready.jsonl", __dir__),
              File.expand_path("fixtures/lemma/worker_response.jsonl", __dir__)]
    enricher = Nabu::LemmaEnrich.new(
      catalog: @catalog, fulltext: @fulltext, shelf: @shelf, language: "lat",
      worker_argv: replay, batch_size: 2
    )
    result = enricher.run!
    assert_equal 2, result.processed
    assert_equal "stanza", result.model
    assert_equal "1.14.0", result.model_version
    assert_equal "la:ittb_nocharlm", result.package
    records = shelf_records
    assert_equal [%w[In in ADP], %w[fronte frons NOUN], %w[pedes pes NOUN],
                  %w[VI vies NOUN], %w[in in ADP], %w[agro ager NOUN],
                  %w[pedes pes NOUN], %w[X x NUM]],
                 records.first.tokens, "real recorded ittb output round-trips into the shelf"
    assert_equal [%w[Dis Dis NOUN], %w[Manibus manus NOUN], %w[sacrum sacer ADJ]],
                 records.last.tokens
  end

  # -- the gold spot-check (the P79-4 trial protocol, wired) ----------------

  def test_spot_check_scores_folded_lemma_accuracy_against_gold_tokens
    # Gold passage the fake worker gets RIGHT (toy rule: "portas" -> "porta").
    make_passage(urn: "urn:d:1:1", text: "portas", sequence: 0,
                 annotations: { "tokens" => [{ "form" => "portas", "lemma" => "porta" }] })
    # Gold passage it gets WRONG ("pedes" -> gold "pes", fake says "peda").
    make_passage(urn: "urn:d:1:2", text: "pedes", sequence: 1,
                 annotations: { "tokens" => [{ "form" => "pedes", "lemma" => "pes" }] })
    Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)

    report = enricher.spot_check(sample: 10)
    row = report.fetch("edr")
    assert_equal 2, row[:gold_tokens]
    assert_equal 2, row[:aligned]
    assert_equal 1, row[:folded_hits]
    assert_in_delta 50.0, row[:accuracy], 0.01
  end

  # -- the Classical Syriac lane: the SEDRA form resolver as its worker ----

  SEDRA_FIXTURE = File.expand_path("fixtures/sedra-lemmas", __dir__)

  def syc_enricher(rule: "all", **)
    Nabu::LemmaEnrich.new(
      catalog: @catalog, fulltext: @fulltext, shelf: @shelf, language: "syc",
      worker_argv: Nabu::LemmaEnrich.worker_argv(language: "syc", sedra_dir: SEDRA_FIXTURE, rule: rule), **
    )
  end

  def syc_records
    records = []
    @shelf.each_record(language: "syc") { |r| records << r }
    records
  end

  def test_syriac_aliases_resolve_to_the_syc_lane
    assert_equal "syc", Nabu::LemmaEnrich.resolve_language("syriac")
    assert_equal "syc", Nabu::LemmaEnrich.resolve_language("syc")
  end

  def test_the_syc_worker_is_the_sedra_resolver_script_not_a_venv
    argv = Nabu::LemmaEnrich.worker_argv(language: "syc", sedra_dir: SEDRA_FIXTURE)
    assert_equal RbConfig.ruby, argv.first
    assert_equal Nabu::LemmaEnrich::SEDRA_WORKER, argv[1]
    assert_equal ["--sedra-dir", SEDRA_FIXTURE, "--rule", "all"], argv.drop(2)
    error = assert_raises(Nabu::Error) do
      Nabu::LemmaEnrich.worker_argv(language: "syc", sedra_dir: File.join(@tmpdir, "absent"))
    end
    assert_match(/sedra/, error.message)
  end

  def test_the_syc_census_prices_at_the_lane_s_own_rate
    make_passage(urn: "urn:d:1:1", text: "ܡܢ", sequence: 0, language: "syc")
    Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
    census = syc_enricher.census
    assert_equal 1, census.uncovered
    assert_in_delta 1.0 / Nabu::LemmaEnrich.rate("syc"), census.eta_seconds, 1e-9
    assert_operator Nabu::LemmaEnrich.rate("syc"), :>, Nabu::LemmaEnrich.rate("lat")
  end

  def test_the_syc_run_shelves_sedra_lemmas_with_their_provenance_and_licence_class
    make_passage(urn: "urn:d:1:1", sequence: 0, language: "syc",
                 text: "ܘܐܣܩܘ ܡܢ ܚܡܝܥܐ ܬܘܕܝܬܐ ܘܢܕܘܪܘ ܢܕܪ̈ܐ ܘܫܠܡܘ ܡܛܠ ܕܗܟܢܐ ܪܚܡܬܘܢ ܒܢ̈ܝ ܐܝܣܪܐܝܠ ܐܡܪ ܡܪܝܐ")
    make_passage(urn: "urn:d:1:2", text: "ܒܢܝ", sequence: 1, language: "syc")
    make_passage(urn: "urn:d:1:3", text: "܀ 5", sequence: 2, language: "syc") # no token: empty
    make_passage(urn: "urn:d:1:4", text: "verba", sequence: 3) # another lane's passage
    Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)

    result = syc_enricher.run!
    assert_equal 2, result.processed
    assert_equal 1, result.skipped_empty
    assert_equal "sedra", result.model
    assert_equal "5.0", result.model_version
    assert_equal "syc:consonantal-exact-all", result.package
    verse, ambiguous = syc_records
    assert_equal "nc", verse.license_class, "the layer carries SEDRA's licence class (CC BY-NC 4.0)"
    assert_equal 14, verse.tokens.size
    assert_equal ["ܘܢܕܘܪܘ", nil, "X"], verse.tokens[4], "a form SEDRA lacks keeps no lemma"
    assert_equal [%w[ܒܢܝ ܒܪܐ AMBIG], %w[ܒܢܝ ܒܢܝ AMBIG]], ambiguous.tokens
    assert_equal "nc", @shelf.state(language: "syc")["license_class"]
    assert_empty shelf_records, "nothing lands in the Latin lane"
  end

  def test_the_first_rule_is_named_in_the_package
    make_passage(urn: "urn:d:1:1", text: "ܒܢܝ", sequence: 0, language: "syc")
    Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)

    result = syc_enricher(rule: "first").run!
    assert_equal "syc:consonantal-exact-first", result.package
    assert_equal [%w[ܒܢܝ ܒܪܐ AMBIG]], syc_records.first.tokens
  end

  # The shelved syc lane projects through the unchanged silver indexer:
  # one row per (passage, folded lemma), the ambiguous candidates each a
  # row, a lemma-less token none — and a lane-scoped view leaves the other
  # lanes' records alone. Every row names SEDRA as the source that
  # asserted it, so it reads as SEDRA's nc, never as the passage's own.
  def test_the_syc_lane_projects_into_silver_passage_lemmas
    sedra = Nabu::Store::Source.create(slug: "sedra", name: "SEDRA", adapter_class: "TestAdapter",
                                       license_class: "nc")
    verse = make_passage(urn: "urn:d:1:1", text: "ܡܢ ܒܢܝ ܘܢܕܘܪܘ", sequence: 0, language: "syc")
    make_passage(urn: "urn:d:1:2", text: "verba", sequence: 1)
    Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
    syc_enricher.run!
    enricher.run!

    result = Nabu::Store::SilverLemmaIndexer.apply!(catalog: @catalog, fulltext: @fulltext,
                                                    shelf: @shelf.lane("syc"))
    assert_equal 1, result.passages_indexed
    rows = @fulltext[Nabu::Store::Indexer::LEMMA_TABLE].where(tier: "silver").all
    assert_equal [verse.id], rows.map { |r| r[:passage_id] }.uniq
    assert_equal %w[ܒܢܝ ܒܪܐ ܡܢ], rows.map { |r| r[:lemma_raw] }.sort
    assert_equal [sedra.id], rows.map { |r| r[:layer_source_id] }.uniq
  end

  # -- the Classical Tibetan lane: ACTib's tags through the anchor map ------

  ACTIB_FIXTURE = File.expand_path("fixtures/actib-layer", __dir__)

  # A canonical/-shaped root over the fixture's three trees.
  def actib_canonical
    root = File.join(@tmpdir, "canonical")
    FileUtils.mkdir_p(File.join(root, "nabu-data"))
    FileUtils.ln_s(File.join(ACTIB_FIXTURE, "actib"), File.join(root, "actib"))
    FileUtils.ln_s(File.join(ACTIB_FIXTURE, "classical-tibetan"), File.join(root, "classical-tibetan"))
    FileUtils.ln_s(File.join(ACTIB_FIXTURE, "nabu-data", "xct"), File.join(root, "nabu-data", "xct"))
    root
  end

  def xct_enricher(**)
    Nabu::LemmaEnrich.new(
      catalog: @catalog, fulltext: @fulltext, shelf: @shelf, language: "xct",
      worker_argv: Nabu::LemmaEnrich.worker_argv(language: "xct", canonical_dir: actib_canonical), **
    )
  end

  # The fixture's held Kangyur passages (urn → text), as a derge-kangyur
  # document, plus one xct passage of another source the lane must not read.
  def kangyur_passages
    kangyur = Nabu::Store::Source.create(slug: "derge-kangyur", name: "Derge Kangyur",
                                         adapter_class: "TestAdapter", license_class: "open")
    doc = Nabu::Store::Document.create(source_id: kangyur.id, urn: "urn:nabu:derge-kangyur:toh1-1", title: "t",
                                       language: "xct", content_sha256: "x", revision: 1, withdrawn: false)
    rows = File.readlines(File.join(ACTIB_FIXTURE, "passages.tsv"), chomp: true).each_with_index.map do |line, i|
      urn, text = line.split("\t", 2)
      Nabu::Store::Passage.create(document_id: doc.id, urn: urn, sequence: i, language: "xct", text: text,
                                  text_normalized: text, content_sha_raw: "x", revision: 1, annotations_json: "{}")
    end
    make_passage(urn: "urn:d:1:1", text: "བོད་སྐད་དུ།", sequence: 0, language: "xct",
                 annotations: { "tokens" => [{ "form" => "བོད་", "lemma" => "བོད་" }] })
    rows
  end

  def xct_records
    records = []
    @shelf.each_record(language: "xct") { |r| records << r }
    records
  end

  def test_tibetan_aliases_resolve_to_the_xct_lane
    assert_equal "xct", Nabu::LemmaEnrich.resolve_language("tibetan")
    assert_equal "xct", Nabu::LemmaEnrich.resolve_language("xct")
  end

  def test_the_xct_worker_is_the_actib_script_over_three_held_trees
    argv = Nabu::LemmaEnrich.worker_argv(language: "xct", canonical_dir: "/c")
    assert_equal [RbConfig.ruby, Nabu::LemmaEnrich::ACTIB_WORKER,
                  "--actib-dir", "/c/actib", "--anchors-dir", "/c/nabu-data/xct/actib-anchors/anchors",
                  "--lexicon-dir", "/c/classical-tibetan"], argv
  end

  def test_the_xct_census_counts_the_kangyur_only
    kangyur_passages
    Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
    census = xct_enricher.census
    assert_equal 14, census.total, "the other source's xct passage is not the lane's"
    assert_equal 0, census.covered, "nor are its lemma rows"
    assert_equal 14, census.uncovered
    assert_in_delta 14 / Nabu::LemmaEnrich.rate("xct"), census.eta_seconds, 1e-9
  end

  def test_the_xct_run_shelves_joined_passages_and_counts_the_rest
    kangyur_passages
    Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)

    result = xct_enricher(batch_size: 5).run!
    assert_equal 13, result.processed
    assert_equal({ "parity" => 1 }, result.unjoined, "the anchor map's near row lands nothing")
    assert_equal 0, result.skipped_empty
    assert_equal "actib", result.model
    assert_equal "2.0", result.model_version
    assert_equal "xct:soas-tags+form-tag-lookup", result.package
    records = xct_records
    assert_equal 13, records.size
    refute_includes records.map(&:urn), "urn:nabu:derge-kangyur:toh1-1:2b.1"
    first = records.first
    assert_equal "derge-kangyur", first.source
    assert_equal "attribution", first.license_class, "ACTib and the lookup tables are CC BY"
    assert_includes first.tokens, ["རྒྱ་གར་", "རྒྱ་གར", "n.prop"]
  end

  # The ACTib records carry ACTib's class (attribution), stricter than the
  # open Kangyur's, so every row names the held actib source as the one
  # that asserted it — the same mechanism as the SEDRA lane.
  def test_the_xct_lane_projects_lemmas_without_a_final_tsheg
    actib = Nabu::Store::Source.create(slug: "actib", name: "ACTib", adapter_class: "TestAdapter",
                                       license_class: "attribution")
    rows = kangyur_passages
    Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
    xct_enricher.run!

    result = Nabu::Store::SilverLemmaIndexer.apply!(catalog: @catalog, fulltext: @fulltext, shelf: @shelf.lane("xct"))
    assert_equal 13, result.passages_indexed
    assert_equal 0, result.skipped_licence
    lemmas = @fulltext[Nabu::Store::Indexer::LEMMA_TABLE].where(passage_id: rows.first.id).select_map(:lemma_raw)
    assert_includes lemmas, "རྒྱ་གར"
    assert_includes lemmas, "དུ་√case"
    refute(lemmas.any? { |lemma| lemma.end_with?("་") })
    silver = @fulltext[Nabu::Store::Indexer::LEMMA_TABLE].where(tier: "silver", language: "xct")
    layer_ids = silver.distinct.select_map(:layer_source_id)
    assert_equal [actib.id], layer_ids
  end
end
