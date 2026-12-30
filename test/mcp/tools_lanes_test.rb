# frozen_string_literal: true

require "test_helper"

module MCP
  # The 2026-10-22 MCP contract bump (one deliberate widening, pinned here):
  # nabu_search gains the CLI's three further lanes — `fuzzy` (search
  # --fuzzy), `translations` (search --translations), `sense` (the `nabu
  # sense` desk) — and nabu_show the `senses` flag (show --senses). Split
  # from tools_test.rb because each lane needs its own real-fixture rig
  # (the trigram scope, the coptic/cdli translation layers, the dcs
  # chapters + sense shelf); the shared assertions stay the contract's:
  # urn + language + license_class + source on every hit, bounded pages,
  # restricted classes excluded by default, absent machinery a note.
  class ToolsLanesTest < Minitest::Test
    include StoreTestDB

    def teardown
      @fulltext&.disconnect
    end

    def payload(result) = JSON.parse(result[:content].fetch(0).fetch(:text))
    def text_of(result) = result[:content].fetch(0).fetch(:text)

    def tools(facet_map: nil)
      Nabu::MCP::Tools.new(catalog: @catalog, fulltext: @fulltext, facet_map: facet_map)
    end

    def call(name, args, facet_map: nil) = tools(facet_map: facet_map).call(name, args)

    # -- the pinned contract (bump 2026-10-22) --------------------------------

    # The schema key sets are frozen; this pin moves only with a deliberate,
    # dated bump (docs/mcp.md records each).
    def test_the_search_and_show_schemas_carry_the_bumped_key_sets
      search = Nabu::MCP::Tools::SEARCH_SCHEMA.fetch(:properties).keys
      # source/axis: the scoping bump (2026-11-10), the CLI's --source/--axis.
      # scan/count: the filtered-walk bump (2026-12-13), the CLI's --scan/--count.
      # by_work: the copies bump (2026-12-20), the CLI's --by-work.
      # sort: the date-order bump (2026-12-23), the CLI's --sort date.
      # tier: the index-tier bump (2026-12-27), the CLI's --tier.
      # offset/total: the paging bump (2026-12-27) — a later page, and the exact total beside a page.
      # exact/word/gold_only/loans/within and the shape lanes sign/charset/signset/max_foreign/min_chars/
      # radical/strokes/char_component/gloss_lines and fold: the filter bump (2026-12-29), the CLI's flags
      # of the same names.
      # quality/min_quality: the text-quality bump (2026-12-30), the CLI's --quality/--min-quality.
      # tokens: the token-query bump (2026-12-30), the CLI's --tokens.
      assert_equal %i[query similar_to lemma morph tokens gloss near window lang license source tier quality
                      min_quality axis from to century date_basis
                      place script kind facets meter meter_pattern words exact word gold_only loans within fold
                      sign charset signset max_foreign min_chars radical strokes char_component gloss_lines lect fuzzy
                      translations annotations
                      sense sense_gloss betacode scan count by_work sort limit offset total include_restricted], search
      show = Nabu::MCP::Tools::SHOW_SCHEMA.fetch(:properties).keys
      # context: the reading-window bump (2026-12-26), the CLI's show --context.
      # roots: the filter bump (2026-12-29), the CLI's show --roots.
      assert_equal %i[urn parallel parallel_lang max_passages segmented senses roots context include_restricted], show
    end

    # The tool-annotations bump (2026-10-22): every registered tool advertises
    # a human-readable title (top-level and in the MCP `annotations` object)
    # and readOnlyHint: true — the surface has no write tools, and clients use
    # the hint to skip confirmation prompts on read-only calls.
    def test_every_tool_carries_a_title_and_the_read_only_hint
      defs = Nabu::MCP::Tools.new(catalog: nil, fulltext: nil).definitions
      assert_equal Nabu::MCP::Tools::TOOLS.size, defs.size
      defs.each do |definition|
        title = definition[:title]
        assert_kind_of String, title, "#{definition[:name]} carries a title"
        refute_empty title.strip, "#{definition[:name]} title is not blank"
        refute_equal definition[:name], title, "#{definition[:name]} title is a display name, not the id"
        assert_equal({ title: title, readOnlyHint: true }, definition[:annotations],
                     "#{definition[:name]} annotations pinned")
      end
      assert_equal defs.size, defs.map { |d| d[:title] }.uniq.size, "titles are distinct"
    end

    # -- fuzzy -----------------------------------------------------------------

    def seed_papyri
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      pap = Nabu::Store::Source.create(slug: "pap", name: "Papyri", adapter_class: "TestAdapter",
                                       license_class: "open")
      private_source = Nabu::Store::Source.create(slug: "adhoc", name: "Ad hoc", adapter_class: "TestAdapter",
                                                  license_class: "research_private")
      add_passage(pap, "urn:d:pap", "urn:d:pap:1", "τῶι στρατηγῶι χαίρειν")
      add_passage(private_source, "urn:d:adhoc", "urn:d:adhoc:1", "στρατηγὸς μυστικός")
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext, fuzzy_slugs: %w[pap adhoc])
    end

    def add_passage(source, doc_urn, urn, text)
      doc = Nabu::Store::Document.create(source_id: source.id, urn: doc_urn, title: "t", language: "grc",
                                         content_sha256: "x", revision: 1, withdrawn: false)
      Nabu::Store::Passage.create(document_id: doc.id, urn: urn, sequence: 0, language: "grc", text: text,
                                  text_normalized: Nabu::Normalize.search_form(text, language: "grc"),
                                  content_sha_raw: "x", revision: 1, withdrawn: false)
    end

    def test_fuzzy_matches_an_infix_fragment_with_the_hit_contract
      seed_papyri
      body = payload(call("nabu_search", { "query" => "ρατηγ", "fuzzy" => true }))
      assert_equal ["urn:d:pap:1"], body.fetch("matches").map { |hit| hit.fetch("urn") },
                   "the research_private hit is excluded by default"
      hit = body.fetch("matches").first
      assert_equal %w[grc open pap], hit.values_at("language", "license_class", "source")
      assert_match(/⟪ρατηγ⟫/, hit.fetch("snippet"), "the fragment is bracketed in the folded snippet")
      assert_equal %w[adhoc pap], body.fetch("coverage")
      assert_match(/fuzzy substring/, body.fetch("note"))

      both = payload(call("nabu_search", { "query" => "ρατηγ", "fuzzy" => true, "include_restricted" => true }))
      assert_equal 2, both.fetch("matches").size
    end

    def test_fuzzy_refuses_the_flags_the_cli_refuses
      seed_papyri
      %w[near lemma morph lect script meter words translations annotations].each do |key|
        value = %w[words translations annotations].include?(key) || "x"
        args = { "query" => "ρατηγ", "fuzzy" => true, key => value }
        args.delete("query") if key == "lemma"
        assert_raises(Nabu::MCP::Tools::InvalidArguments, key) { call("nabu_search", args) }
      end
      error = assert_raises(Nabu::MCP::Tools::InvalidArguments) do
        call("nabu_search", { "query" => "ρα", "fuzzy" => true })
      end
      assert_match(/under 3 characters/, error.message, "the trigram floor is a usage error, named")
    end

    # Query::Pattern on the MCP surface, the CLI's behaviour exactly: the
    # fragment lane anchors a starred fragment and says so in a
    # present-only `pattern` key; text search refuses a suffix pattern as
    # a usage error naming what works.
    def test_fuzzy_suffix_pattern_anchors_and_says_how_it_was_read
      seed_papyri
      body = payload(call("nabu_search", { "query" => "*ηγωι", "fuzzy" => true }))
      assert_equal(["urn:d:pap:1"], body.fetch("matches").map { |hit| hit.fetch("urn") })
      assert_equal %(pattern "*ηγωι": the fragment "ηγωι" at the end of a word), body.fetch("pattern")

      inside = payload(call("nabu_search", { "query" => "*ρατηγ", "fuzzy" => true }))
      assert_empty inside.fetch("matches"), "ρατηγ never ends a word here"

      plain = payload(call("nabu_search", { "query" => "ρατηγ", "fuzzy" => true }))
      refute plain.key?("pattern"), "a plain fragment: the payload keeps its frozen shape"
    end

    def test_text_search_refuses_suffix_and_wildcard_patterns
      seed_papyri
      [{ "query" => "*ηγωι" }, { "query" => "*ηγ*", "count" => true }, { "query" => "χαίρειν", "near" => "λ?γος" },
       { "query" => "λ?γος", "fuzzy" => true }].each do |args|
        error = assert_raises(Nabu::MCP::Tools::InvalidArguments, args.inspect) { call("nabu_search", args) }
        assert_match(/is an? .*pattern/, error.message)
        refute_match(/search --fuzzy/, error.message, "the MCP refusal speaks the MCP's own arguments")
      end
    end

    # -- betacode (contract bump 2026-10-22, the CLI's search --betacode) ------

    def test_betacode_decodes_the_query_and_echoes_the_decode
      seed_papyri
      body = payload(call("nabu_search", { "query" => "xai/rein", "betacode" => true }))
      assert_equal(["urn:d:pap:1"], body.fetch("matches").map { |hit| hit.fetch("urn") })
      assert_equal({ "query" => "χαίρειν" }, body.fetch("betacode"), "the decode rides a present-only key")

      plain = payload(call("nabu_search", { "query" => "xai/rein" }))
      assert_empty plain.fetch("matches"), "without the flag the Latin letters are searched as typed"
      refute plain.key?("betacode"), "flag off: the payload is byte-identical to the frozen shape"
    end

    def test_betacode_composes_with_the_fuzzy_lane_case_blind
      seed_papyri
      body = payload(call("nabu_search", { "query" => "RATHG", "fuzzy" => true, "betacode" => true }))
      assert_equal(["urn:d:pap:1"], body.fetch("matches").map { |hit| hit.fetch("urn") })
      assert_equal({ "query" => "ρατηγ" }, body.fetch("betacode"))
    end

    def test_betacode_misses_are_notes_that_still_name_the_decode
      seed_papyri
      body = payload(call("nabu_search", { "query" => "zzzz", "betacode" => true }))
      assert_empty body.fetch("matches")
      assert_equal({ "query" => "ζζζζ" }, body.fetch("betacode"))
    end

    def test_betacode_refuses_what_it_cannot_decode
      seed_papyri
      [{ "betacode" => true, "limit" => 3 },
       { "sense" => "finger", "betacode" => true },
       { "similar_to" => "urn:d:pap:1", "betacode" => true },
       { "query" => "mh=nin", "betacode" => "yes" }].each do |args|
        assert_raises(Nabu::MCP::Tools::InvalidArguments, args.inspect) { call("nabu_search", args) }
      end
    end

    def test_fuzzy_without_the_trigram_index_is_a_note
      seed_papyri
      @fulltext.drop_table(Nabu::Store::Indexer::TRIGRAM_TABLE)
      assert_match(/no fuzzy index/, text_of(call("nabu_search", { "query" => "ρατηγ", "fuzzy" => true })))
    end

    # -- translations ----------------------------------------------------------

    def seed_translations(build: true)
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      coptic = Nabu::Store::Source.create(slug: "coptic-scriptorium", name: "Coptic SCRIPTORIUM",
                                          adapter_class: "Nabu::Adapters::CopticScriptorium",
                                          license_class: "attribution")
      Nabu::Store::Loader.new(db: @catalog, source: coptic)
                         .load_from(Nabu::Adapters::CopticScriptorium.new,
                                    workdir: Nabu::TestSupport.fixtures("coptic-scriptorium"), full: true)
      Nabu::Store::TranslationIndex.rebuild!(catalog: @catalog, fulltext: @fulltext) if build
    end

    def test_translations_finds_the_original_passage_and_names_its_layer
      seed_translations
      body = payload(call("nabu_search", { "query" => '"brothers according to the flesh"',
                                           "translations" => true }))
      hit = body.fetch("matches").first
      assert_equal "urn:nabu:coptic-scriptorium:ap.100.monbeg:1.1", hit.fetch("urn")
      assert_equal %w[cop attribution coptic-scriptorium translation],
                   hit.values_at("language", "license_class", "source", "layer")
      assert_match(/⟪brothers according to the flesh⟫/, hit.fetch("snippet"))
      refute_empty hit.fetch("text"), "the original passage rides along"
      assert_equal "coptic-scriptorium", body.fetch("coverage").first.fetch("source")
    end

    def test_translations_composes_with_lang_license_limit_only
      seed_translations
      assert_empty payload(call("nabu_search", { "query" => "brothers", "translations" => true,
                                                 "lang" => "akk" })).fetch("matches")
      error = assert_raises(Nabu::MCP::Tools::InvalidArguments) do
        call("nabu_search", { "query" => "brothers", "translations" => true, "from" => -100 })
      end
      assert_match(/translations composes with .* only \(not from\)/, error.message)
    end

    def test_translations_without_the_lane_is_the_build_hint_note
      seed_translations(build: false)
      assert_match(/rake index:translations/,
                   text_of(call("nabu_search", { "query" => "brothers", "translations" => true })))
    end

    # The sibling-editions arm (the CLI's search --translations, both
    # lanes): the English Perseus edition answers, each hit the ORIGINAL
    # Greek passage the matching English line aligns to, with the line,
    # its urn and the span it covers — the same answer as the command line.
    def seed_editions
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      perseus = Nabu::Store::Source.create(slug: "perseus-greek", name: "Perseus Greek",
                                           adapter_class: "Nabu::Adapters::Perseus", license_class: "attribution")
      Nabu::Store::Loader.new(db: @catalog, source: perseus)
                         .load_from(Nabu::Adapters::Perseus.new(translations: true),
                                    workdir: File.join(Nabu::TestSupport.fixtures("perseus"), "greekLit"), full: true)
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
    end

    def editions_registry
      entry = Struct.new(:slug, :translations)
      registry = Object.new
      registry.define_singleton_method(:each_source) { |&block| [entry.new("perseus-greek", true)].each(&block) }
      registry
    end

    def test_translations_reach_sibling_editions_and_return_the_original
      seed_editions
      tools = Nabu::MCP::Tools.new(catalog: @catalog, fulltext: @fulltext, registry: editions_registry)
      body = payload(tools.call("nabu_search", { "query" => "anger", "translations" => true, "lang" => "grc" }))

      hit = body.fetch("edition_matches").first
      assert_equal "urn:cts:greekLit:tlg0012.tlg001.perseus-grc2:1.1", hit.fetch("urn")
      assert_equal %w[grc attribution perseus-greek], hit.values_at("language", "license_class", "source")
      assert_equal ["urn:cts:greekLit:tlg0012.tlg001.perseus-eng4:1.1", "eng"],
                   hit.values_at("translation_urn", "translation_language")
      assert_equal %w[1.1 2.19], hit.values_at("covers_first", "covers_last")
      assert_equal "Samuel Butler", hit.fetch("translator"), "which English translation matched"
      assert_match(/the ⟪anger⟫/, hit.fetch("snippet"))
      assert_match(/\Aμῆνιν/, hit.fetch("text"))
      assert_equal [{ "source" => "perseus-greek", "translation_documents" => 3 }], body.fetch("edition_coverage")
      assert_match(/1 matches.*sibling translation editions/, body.fetch("edition_note"))
      assert_empty body.fetch("matches"), "the annotation lane answers beside it (nothing held there)"
      refute body.key?("lane_missing")
    end

    def test_an_unbuilt_annotation_lane_is_named_while_the_editions_answer
      seed_editions
      @fulltext.drop_table(Nabu::Store::TranslationIndex::TABLE)
      @fulltext.drop_table(Nabu::Store::TranslationIndex::SCOPE_TABLE)
      tools = Nabu::MCP::Tools.new(catalog: @catalog, fulltext: @fulltext, registry: editions_registry)
      body = payload(tools.call("nabu_search", { "query" => "anger", "translations" => true, "lang" => "grc" }))

      assert_equal 1, body.fetch("edition_matches").size
      assert_match(/rake index:translations/, body.fetch("lane_missing"))
      assert_empty body.fetch("coverage")
    end

    def test_translations_without_a_registry_search_no_editions
      seed_editions
      body = payload(call("nabu_search", { "query" => "anger", "translations" => true, "lang" => "grc" }))
      assert_empty body.fetch("edition_matches")
      assert_empty body.fetch("edition_coverage")
    end

    # -- annotations (bump 2026-11-07, the CLI's search --annotations) ---------
    # One additive schema key: the declared annotation-layer lane
    # (Query::AnnotationSearch) on the translations lane's shape.

    def seed_annotations(build: true)
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      Nabu::TestSupport.load_annotation_corpus(@catalog)
      Nabu::Store::AnnotationIndex.rebuild!(catalog: @catalog, fulltext: @fulltext) if build
    end

    def test_annotations_finds_the_passage_and_names_its_layer
      seed_annotations
      body = payload(call("nabu_search", { "query" => "praesul", "annotations" => true }))
      hit = body.fetch("matches").first
      assert_equal "urn:nabu:cantus:455843:1", hit.fetch("urn")
      assert_equal %w[lat open cantus standardized], hit.values_at("language", "license_class", "source", "layer")
      assert_match(/⟪praesul⟫/, hit.fetch("snippet"))
      assert_includes hit.fetch("text"), "presul", "the passage's own spelling rides along"
      assert_equal(%w[cantus korpus16], body.fetch("coverage").map { |row| row.fetch("source") })
      assert_match(/declared annotation layers/, body.fetch("note"))
    end

    def test_annotations_composes_with_lang_license_limit_only
      seed_annotations
      assert_empty payload(call("nabu_search", { "query" => "praesul", "annotations" => true,
                                                 "lang" => "sl" })).fetch("matches")
      refute_empty payload(call("nabu_search", { "query" => "prasnik", "annotations" => true,
                                                 "lang" => "sl", "limit" => 1 })).fetch("matches")
      error = assert_raises(Nabu::MCP::Tools::InvalidArguments) do
        call("nabu_search", { "query" => "praesul", "annotations" => true, "from" => -100 })
      end
      assert_match(/annotations composes with .* only \(not from\)/, error.message)
      assert_raises(Nabu::MCP::Tools::InvalidArguments, "one lane per call") do
        call("nabu_search", { "query" => "praesul", "annotations" => true, "translations" => true })
      end
      assert_raises(Nabu::MCP::Tools::InvalidArguments, "the lane needs a query") do
        call("nabu_search", { "annotations" => true })
      end
    end

    def test_annotations_without_the_lane_is_the_build_hint_note
      seed_annotations(build: false)
      assert_match(/rake index:annotations/,
                   text_of(call("nabu_search", { "query" => "praesul", "annotations" => true })))
    end

    # -- the token-gloss lane (gloss with no lemma; bump 2026-11-05) -----------
    # `gloss` alone (no query, no lemma) was a usage error; it now searches
    # the glosses ACROSS lemmas (Store::GlossIndex). Additive: no schema key
    # moves, and gloss WITH lemma keeps its filter contract.

    def seed_glosses(build: true)
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      { "bhsa" => Nabu::Adapters::Bhsa, "achemenet" => Nabu::Adapters::Achemenet }.each do |slug, adapter|
        source = Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: adapter.name,
                                            license_class: "open")
        Nabu::Store::Loader.new(db: @catalog, source: source)
                           .load_from(adapter.new, workdir: Nabu::TestSupport.fixtures(slug), full: true)
      end
      Nabu::Store::GlossIndex.rebuild!(catalog: @catalog, fulltext: @fulltext) if build
    end

    def test_gloss_alone_finds_words_across_lemmas_and_sources
      seed_glosses
      body = payload(call("nabu_search", { "gloss" => "king" }))
      words = body.fetch("matches")
      assert_includes words.map { |hit| hit.values_at("source", "lemma", "gloss") }, %w[achemenet šarru king]
      assert_includes words.map { |hit| hit.values_at("source", "language", "lemma") }, %w[bhsa hbo מלך]
      sarru = words.find { |hit| hit.fetch("lemma") == "šarru" }
      assert_match(/\Aurn:nabu:achemenet:/, sarru.fetch("urn"), "the first attestation")
      assert_equal "open", sarru.fetch("license_class")
      assert_operator sarru.fetch("tokens"), :>=, sarru.fetch("passages")
      refute_empty sarru.fetch("form")
      assert_equal(%w[achemenet bhsa], body.fetch("coverage").map { |row| row.fetch("source") })
      assert_equal(%w[bhsa], payload(call("nabu_search", { "gloss" => "king", "lang" => "arc" }))
                               .fetch("matches").map { |hit| hit.fetch("source") })
    end

    def test_gloss_alone_composes_with_lang_license_limit_only
      seed_glosses
      error = assert_raises(Nabu::MCP::Tools::InvalidArguments) do
        call("nabu_search", { "gloss" => "king", "query" => "x" })
      end
      assert_match(/gloss composes with .* only \(not query\)/, error.message)
      assert_empty payload(call("nabu_search", { "gloss" => "zzyzx" })).fetch("matches")
    end

    def test_gloss_alone_without_the_lane_is_the_build_hint_note
      seed_glosses(build: false)
      assert_match(/rake index:glosses/, text_of(call("nabu_search", { "gloss" => "king" })))
    end

    # -- the sense desk + show senses (real dcs fixtures) -----------------------

    ANGULA = "urn:nabu:dcs:5:3363:2612"

    def facet_map
      @facet_map ||= Nabu::FacetMap.load(File.join(Nabu::Config::PROJECT_ROOT, "config", "facet_map.yml"))
    end

    def seed_dcs
      @fulltext = nil
      map = facet_map
      @catalog = class_template_db do |db|
        source = Nabu::Store::Source.create(slug: "dcs", name: "DCS", adapter_class: "Nabu::Adapters::Dcs",
                                            license_class: "attribution")
        fixtures = Nabu::TestSupport.fixtures("dcs")
        Nabu::Store::Loader.new(db: db, source: source, ledger: nil)
                           .load_from(Nabu::Adapters::Dcs.new, workdir: fixtures)
        Nabu::Store::DictionaryLoader.new(db: db, source: source)
                                     .load_from(Nabu::Adapters::DcsLexiconLane.new, workdir: fixtures)
        Nabu::Store::PassageFacetBuilder.rebuild!(catalog: db, facet_map: map)
      end
    end

    def test_the_sense_desk_serves_senses_and_citing_tokens
      seed_dcs
      body = payload(call("nabu_search", { "sense" => "finger" }, facet_map: facet_map))
      assert_equal %w[sense finger], body.values_at("type", "query")
      assert_equal [1, 1], body.values_at("sense_total", "passage_total")
      sense = body.fetch("senses").first
      assert_equal %w[59344 dcs-senses finger], sense.values_at("id", "shelf", "headword")
      hit = body.fetch("matches").first
      assert_equal [ANGULA, "attribution", "dcs"], hit.values_at("urn", "license_class", "source")
      assert_equal 25, hit.fetch("tokens").size
      assert_includes hit.fetch("tokens"), { "form" => "aṅgulāni", "lemma" => "aṅgula", "ids" => %w[59344] }

      gloss = payload(call("nabu_search", { "sense" => "linear measure", "sense_gloss" => true },
                           facet_map: facet_map))
      assert_equal(%w[59344], gloss.fetch("senses").map { |row| row.fetch("id") })
    end

    def test_the_sense_desk_refuses_other_search_args_and_notes_absent_machinery
      seed_dcs
      assert_raises(Nabu::MCP::Tools::InvalidArguments) do
        call("nabu_search", { "sense" => "finger", "lang" => "san" }, facet_map: facet_map)
      end
      assert_raises(Nabu::MCP::Tools::InvalidArguments) do
        call("nabu_search", { "query" => "x", "sense_gloss" => true }, facet_map: facet_map)
      end
      assert_match(/facet map/, text_of(call("nabu_search", { "sense" => "finger" })))
    end

    def test_show_senses_lists_the_citing_tokens_and_resolves_their_ids
      seed_dcs
      shown = payload(call("nabu_show", { "urn" => ANGULA, "senses" => true }, facet_map: facet_map))
      rows = shown.fetch("senses")
      assert_includes rows, { "form" => "sthaulyāni", "lemma" => "sthaulya", "ids" => %w[25248 25258] }
      assert_equal "finger", shown.dig("sense_entries", "59344", "headword")

      plain = payload(call("nabu_show", { "urn" => ANGULA }, facet_map: facet_map))
      refute plain.key?("senses"), "flag off = byte-identical payload"
      refute plain.key?("sense_entries")
    end

    def test_show_senses_on_a_document_marks_each_citing_passage
      seed_dcs
      document = @catalog[:passages].where(Sequel[:passages][:urn] => ANGULA).join(:documents, id: :document_id)
                                    .get(Sequel[:documents][:urn])
      shown = payload(call("nabu_show", { "urn" => document, "senses" => true, "max_passages" => 200 },
                           facet_map: facet_map))
      line = shown.fetch("passages").find { |row| row.fetch("urn") == ANGULA }
      assert_equal(25, line.fetch("senses").count { |row| row.fetch("ids") == %w[59344] })
      assert shown.fetch("sense_entries").key?("59344")
    end
  end
end
