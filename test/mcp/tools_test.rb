# frozen_string_literal: true

require "test_helper"

module MCP
  # Nabu::MCP::Tools (P8-1) — the tool contract over the Query classes. Same
  # rig as the query tests: fresh in-memory catalog + separate in-memory
  # fulltext, real Indexer rebuild. The contract points under test are the
  # packet's fixed ones: bounded outputs with honest truncation notes,
  # urn + language + license_class on EVERY passage, research_private/
  # restricted default-excluded from every tool, no-match coverage hints,
  # and the graceful degradation shapes (missing index, missing catalog,
  # SQLITE_BUSY).
  class ToolsTest < Minitest::Test
    include StoreTestDB

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      @open = Nabu::Store::Source.create(
        slug: "perseus", name: "Perseus", adapter_class: "TestAdapter",
        license_class: "open", enabled: true, last_sync_at: Time.utc(2026, 7, 1)
      )
      @private = Nabu::Store::Source.create(
        slug: "adhoc", name: "Ad hoc", adapter_class: "TestAdapter",
        license_class: "research_private", enabled: true
      )
    end

    def teardown
      @fulltext.disconnect
    end

    # -- rig -------------------------------------------------------------------

    def tools(catalog: @catalog, fulltext: @fulltext, ledger: nil, links: nil, registry: nil,
              enabled_slugs: nil, pleiades: nil, sign_list: nil, tibetan_words: nil, lects: nil,
              readings: nil, hieroglyphs: nil, lect_rules: nil, lect_override_tiers: nil,
              vectors: nil, jsesh_signs: nil)
      Nabu::MCP::Tools.new(catalog: catalog, fulltext: fulltext, ledger: ledger, links: links,
                           registry: registry, enabled_slugs: enabled_slugs, pleiades: pleiades,
                           sign_list: sign_list, tibetan_words: tibetan_words, lects: lects,
                           readings: readings, hieroglyphs: hieroglyphs, lect_rules: lect_rules,
                           lect_override_tiers: lect_override_tiers, vectors: vectors,
                           jsesh_signs: jsesh_signs)
    end

    def make_document(source: @open, urn: "urn:d:1", title: "Iliad", language: "grc",
                      license_override: nil, withdrawn: false)
      Nabu::Store::Document.create(
        source_id: source.id, urn: urn, title: title, language: language,
        license_override: license_override, content_sha256: "x",
        revision: 1, withdrawn: withdrawn
      )
    end

    def make_passage(document, urn:, text:, sequence:, language: "grc", lemmas: nil, tokens: nil)
      annotations = if lemmas || tokens
                      pairs = (lemmas || []).map { |lemma, form| { "lemma" => lemma, "form" => form } }
                      JSON.generate({ "tokens" => pairs + (tokens || []) })
                    else
                      "{}"
                    end
      Nabu::Store::Passage.create(
        document_id: document.id, urn: urn, sequence: sequence, language: language,
        text: text, text_normalized: Nabu::Normalize.search_form(text, language: language),
        annotations_json: annotations, content_sha_raw: "x", revision: 1
      )
    end

    def rebuild!
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
    end

    # A small corpus: an open Greek document with three passages, an English
    # sibling edition (same CTS work) for --parallel, and one research_private
    # passage carrying a UNIQUE token (μυστικον) so leak tests can probe for it.
    def seed_corpus
      @grc = make_document(urn: "urn:cts:greekLit:tlg0012.tlg001.perseus-grc2")
      make_passage(@grc, urn: "#{@grc.urn}:1.1", text: "μῆνιν ἄειδε θεά", sequence: 0)
      make_passage(@grc, urn: "#{@grc.urn}:1.2", text: "οὐλομένην ἄειδε", sequence: 1)
      make_passage(@grc, urn: "#{@grc.urn}:1.3", text: "ἄλγε ἔθηκεν", sequence: 2)
      @eng = make_document(urn: "urn:cts:greekLit:tlg0012.tlg001.perseus-eng4",
                           title: "Iliad (English)", language: "eng")
      make_passage(@eng, urn: "#{@eng.urn}:1.1", text: "Sing, goddess, the wrath", sequence: 0,
                         language: "eng")
      @secret = make_document(source: @private, urn: "urn:nabu:adhoc:notes",
                              title: "Private notes", language: "grc")
      make_passage(@secret, urn: "urn:nabu:adhoc:notes:1", text: "μυστικον ἄειδε σημειον",
                            sequence: 0)
      rebuild!
      # These fixtures write documents/passages directly (bypassing the loader,
      # the only sanctioned stats writer), so re-derive the source_stats table
      # the P42-7 holdings read consumes — a real loaded corpus would have it
      # maintained at write time.
      Nabu::Store::SourceStats.derive!(@catalog, note: "test")
    end

    # P42-r2: the adversarial census corpus — every edge the stats-composed
    # status must reproduce, with the effective-class truth worked out here:
    #
    # perseus (open):        urn:c:open:live        grc ×2 + eng ×1 live (+1 withdrawn grc)  → open
    #                        urn:c:open:overridden  grc ×1 + lat ×1 live (+1 withdrawn eng),
    #                                               override restricted (visible → excluded) → restricted
    #                        urn:c:open:withdrawn   withdrawn doc, its passage dead both grains
    # adhoc (research_private): urn:c:priv:live     grc ×1 + NULL-language ×1 → research_private
    #                                               (the NULL passage must NOT leak into languages)
    #                        urn:c:priv:freed       lat ×1 + grc ×1 live,
    #                                               override open (excluded → visible) → open
    # runic (odbl):          urn:c:runic:live       non ×1 + NULL-language ×1 → odbl
    #
    # Effective passage census: open 5 (grc 3, eng 1, lat 1), odbl 2 (non 1,
    # NULL 1), restricted 2, research_private 2. Visible: 7 passages, 3 docs,
    # languages {grc 3, eng 1, lat 1, non 1, NULL 1}.
    def seed_census_corpus
      @runic = Nabu::Store::Source.create(
        slug: "runic", name: "Runic", adapter_class: "TestAdapter",
        license_class: "odbl", enabled: true
      )
      seed_census_open_docs
      seed_census_private_docs
      seed_census_runic_docs
    end

    def seed_census_open_docs
      live = make_document(urn: "urn:c:open:live")
      make_passage(live, urn: "#{live.urn}:1", text: "alpha", sequence: 0)
      make_passage(live, urn: "#{live.urn}:2", text: "beta", sequence: 1)
      make_passage(live, urn: "#{live.urn}:3", text: "gamma", sequence: 2, language: "eng")
      make_passage(live, urn: "#{live.urn}:4", text: "hidden", sequence: 3)
      @catalog[:passages].where(urn: "#{live.urn}:4").update(withdrawn: true)

      overridden = make_document(urn: "urn:c:open:overridden", license_override: "restricted")
      make_passage(overridden, urn: "#{overridden.urn}:1", text: "delta", sequence: 0)
      make_passage(overridden, urn: "#{overridden.urn}:2", text: "epsilon", sequence: 1, language: "lat")
      make_passage(overridden, urn: "#{overridden.urn}:3", text: "gone", sequence: 2, language: "eng")
      @catalog[:passages].where(urn: "#{overridden.urn}:3").update(withdrawn: true)

      dead = make_document(urn: "urn:c:open:withdrawn", withdrawn: true)
      make_passage(dead, urn: "#{dead.urn}:1", text: "zeta", sequence: 0)
    end

    def seed_census_private_docs
      plain = make_document(source: @private, urn: "urn:c:priv:live")
      make_passage(plain, urn: "#{plain.urn}:1", text: "eta", sequence: 0)
      make_passage(plain, urn: "#{plain.urn}:2", text: "theta", sequence: 1, language: nil)

      freed = make_document(source: @private, urn: "urn:c:priv:freed", license_override: "open")
      make_passage(freed, urn: "#{freed.urn}:1", text: "iota", sequence: 0, language: "lat")
      make_passage(freed, urn: "#{freed.urn}:2", text: "kappa", sequence: 1)
    end

    def seed_census_runic_docs
      doc = make_document(source: @runic, urn: "urn:c:runic:live", language: "non")
      make_passage(doc, urn: "#{doc.urn}:1", text: "runar", sequence: 0, language: "non")
      make_passage(doc, urn: "#{doc.urn}:2", text: "stafr", sequence: 1, language: nil)
    end

    def call(name, arguments = {})
      tools.call(name, arguments)
    end

    def payload(result)
      JSON.parse(result[:content].fetch(0).fetch(:text))
    end

    def text_of(result)
      result[:content].fetch(0).fetch(:text)
    end

    # -- definitions -----------------------------------------------------------

    def test_definitions_lists_the_tools_with_json_schemas
      defs = tools.definitions
      assert_equal(%w[nabu_search nabu_show nabu_concord nabu_align nabu_define nabu_etym
                      nabu_parallels nabu_cognates nabu_links nabu_char nabu_place nabu_signs
                      nabu_clarify nabu_entity nabu_lemma nabu_collocates nabu_keywords nabu_freq
                      nabu_list
                      nabu_language nabu_vocab nabu_person nabu_kind nabu_status],
                   defs.map { |d| d[:name] })
      defs.each do |definition|
        refute_empty definition[:description]
        schema = definition[:inputSchema]
        assert_equal "object", schema[:type]
        assert_kind_of Hash, schema[:properties]
      end
    end

    def test_descriptions_teach_the_license_stance_and_urn_shapes
      defs = tools.definitions.to_h { |d| [d[:name], d[:description]] }
      assert_match(/license/i, defs.fetch("nabu_search"))
      assert_match(/urn:cts:/, defs.fetch("nabu_show"), "show teaches a urn example")
    end

    # -- nabu_search: text + lemma modes ----------------------------------------

    def test_search_returns_hits_with_urn_language_and_license_on_every_passage
      seed_corpus
      result = call("nabu_search", { "query" => "μηνιν" })

      refute result[:isError]
      hits = payload(result).fetch("matches")
      assert_equal 1, hits.size
      hit = hits.first
      assert_equal "#{@grc.urn}:1.1", hit.fetch("urn")
      assert_equal "grc", hit.fetch("language")
      assert_equal "open", hit.fetch("license_class")
      assert_equal "perseus", hit.fetch("source")
      assert_equal "μῆνιν ἄειδε θεά", hit.fetch("text")
    end

    # The starved filtered window (P35-6, dev-loop §6b): MCP asks limit+1,
    # so limit 1 makes the inner window 20 — twenty short lat rows fill it,
    # and a catalog-side filter (license here; lang rides in the MATCH since
    # P42-3) empties it. The page is now completed by walking every match
    # through the filters, so an empty answer is the truth and a match
    # beyond the window is found.
    def seed_starved_window(nc_hit: false)
      lat = make_document(urn: "urn:w:lat", language: "lat")
      20.times do |i|
        make_passage(lat, urn: "urn:w:lat:#{i}", text: "arma virumque cano", sequence: i, language: "lat")
      end
      grc = make_document(urn: "urn:w:grc", language: "grc")
      make_passage(grc, urn: "urn:w:grc:1", sequence: 0,
                        text: "arma sits far down the rank because this passage carries many more words than the rest")
      if nc_hit
        nc = Nabu::Store::Source.create(slug: "nc", name: "NC", adapter_class: "TestAdapter", license_class: "nc")
        nc_doc = make_document(source: nc, urn: "urn:w:nc", language: "lat")
        make_passage(nc_doc, urn: "urn:w:nc:1", sequence: 0, language: "lat",
                             text: "arma once more, in a long line that ranks below every short one")
      end
      rebuild!
    end

    def test_search_starved_filtered_page_is_walked_before_it_answers
      seed_starved_window

      result = call("nabu_search", { "query" => "arma", "license" => "nc", "limit" => 1 })
      refute result[:isError]
      body = payload(result)
      assert_empty body.fetch("matches")
      assert_match(/it held every match of the term, each read under the filters/, body.fetch("note"),
                   "the empty page says it read every match through the filters")
      refute_match(/page may be incomplete/, body.fetch("note"), "a whole walk leaves nothing to doubt")

      honest = payload(call("nabu_search", { "query" => "arma", "lang" => "lat", "limit" => 1 }))
      refute_match(/page may be incomplete/, honest.fetch("note"), "a full page carries no hint")

      # P42-3: the lang filter that USED to starve this exact corpus now
      # rides in the MATCH — the grc hit beyond the old window is found.
      fixed = payload(call("nabu_search", { "query" => "arma", "lang" => "grc", "limit" => 1 }))
      assert_equal ["urn:w:grc:1"], fixed.fetch("matches").map { |hit| hit.fetch("urn") },
                   "the in-MATCH lang filter reaches past the homograph wall over MCP too"
      refute_match(/page may be incomplete/, fixed["note"].to_s)
    end

    # The completed walk on the other lanes (CatalogJoin#walked_page): the
    # tool's note carries the same line as the command line's footer.
    def test_search_lanes_say_a_short_filtered_page_holds_every_match
      seed_starved_window

      body = payload(call("nabu_search", { "query" => "arma", "near" => "cano", "lang" => "lat", "limit" => 25 }))
      assert_equal 20, body.fetch("matches").size, "the twenty Latin rows, every one"
      assert_includes body.fetch("note"), Nabu::Query::CatalogJoin::WALK_COMPLETE_NOTE
      refute_match(/page may be incomplete/, body.fetch("note"))
    end

    def test_search_finds_the_filtered_match_beyond_the_window
      seed_starved_window(nc_hit: true)

      body = payload(call("nabu_search", { "query" => "arma", "license" => "nc", "limit" => 1 }))
      assert_equal ["urn:w:nc:1"], body.fetch("matches").map { |hit| hit.fetch("urn") },
                   "the CLI's filtered walk serves the MCP page too"
    end

    # scan (the CLI's --scan): every match walked through the filters, no
    # ceiling; needs a filter; text or lemma, never with near/words.
    def test_search_scan_walks_every_match_and_needs_a_filter
      seed_starved_window(nc_hit: true)

      body = payload(call("nabu_search", { "query" => "arma", "license" => "nc", "scan" => true }))
      assert_equal(["urn:w:nc:1"], body.fetch("matches").map { |hit| hit.fetch("urn") })
      assert_match(/corpus-order scan of the filtered set/, body.fetch("note"))

      error = assert_raises(Nabu::MCP::Tools::InvalidArguments) do
        call("nabu_search", { "query" => "arma", "scan" => true })
      end
      assert_match(/scan is the filter-first walk — give a filter/, error.message)
      assert_raises(Nabu::MCP::Tools::InvalidArguments) do
        call("nabu_search", { "query" => "arma", "near" => "cano", "lang" => "lat", "scan" => true })
      end
    end

    def test_search_lemma_scan_walks_every_attestation
      doc = make_document(urn: "urn:l:a")
      25.times do |i|
        make_passage(doc, urn: "urn:l:a:#{i}", text: "λέγειν", sequence: i, lemmas: [%w[λέγω λέγειν]])
      end
      nc = Nabu::Store::Source.create(slug: "nc", name: "NC", adapter_class: "TestAdapter", license_class: "nc")
      make_passage(make_document(source: nc, urn: "urn:l:z"), urn: "urn:l:z:1", text: "εἶπας", sequence: 0,
                                                              lemmas: [%w[λέγω εἶπας]])
      rebuild!

      body = payload(call("nabu_search", { "lemma" => "λέγω", "source" => "nc", "scan" => true }))
      assert_equal(["urn:l:z:1"], body.fetch("matches").map { |hit| hit.fetch("urn") })
      counted = payload(call("nabu_search", { "lemma" => "λέγω", "source" => "nc", "count" => true }))
      assert_equal 1, counted.fetch("count")
    end

    # count (the CLI's --count): the exact total under the filters, no page;
    # restricted license classes stay out of the total unless asked for.
    def test_search_count_totals_the_matches_under_the_filters
      seed_starved_window(nc_hit: true)
      hidden = make_document(source: @private, urn: "urn:w:priv", language: "lat")
      make_passage(hidden, urn: "urn:w:priv:1", text: "arma privata", sequence: 0, language: "lat")
      rebuild!

      body = payload(call("nabu_search", { "query" => "arma", "count" => true }))
      assert_equal 22, body.fetch("count"), "every visible match, the restricted one held out"
      refute body.key?("matches"), "a count carries no page"
      assert_match(/every match counted/, body.fetch("note"))
      assert_equal 23, payload(call("nabu_search", { "query" => "arma", "count" => true,
                                                     "include_restricted" => true })).fetch("count")
      assert_equal 1, payload(call("nabu_search", { "query" => "arma", "license" => "nc",
                                                    "count" => true })).fetch("count")

      error = assert_raises(Nabu::MCP::Tools::InvalidArguments) do
        call("nabu_search", { "query" => "arma", "near" => "cano", "count" => true })
      end
      assert_match(/count totals/, error.message)
    end

    # -- the ubiquitous-term guard (P42-2) over MCP ---------------------------
    # nabu_search runs the same Query::Search plain path as the CLI, so the
    # guard applies here too; the honesty clause rides the EXISTING free-text
    # note field (additive — the frozen response shape gains no key). The
    # census-scaled threshold is stubbed down to fire on a fixture corpus.
    def with_ubiquity_threshold(value)
      original = Nabu::Query::Search.method(:ubiquity_threshold)
      Nabu::Query::Search.singleton_class.define_method(:ubiquity_threshold) { value }
      yield
    ensure
      Nabu::Query::Search.singleton_class.define_method(:ubiquity_threshold, original)
    end

    def test_search_ubiquitous_term_note_rides_the_note_field
      seed_corpus # ἄειδε appears in 4 passages — df 4 crosses a threshold of 2

      result = with_ubiquity_threshold(2) { call("nabu_search", { "query" => "αειδε" }) }
      refute result[:isError]
      body = payload(result)
      refute_empty body.fetch("matches")
      assert_match(/term too common to rank — corpus-wide sample/, body.fetch("note"),
                   "the skipped rank must be announced on the MCP surface too")
      body.fetch("matches").each do |hit|
        assert hit.key?("urn") && hit.key?("language") && hit.key?("license_class"),
               "the corpus-order page keeps the frozen match shape"
      end

      ranked = payload(call("nabu_search", { "query" => "αειδε" }))
      refute_match(/too common to rank/, ranked.fetch("note"),
                   "below the real threshold the note is byte-identical to before P42-2")
    end

    # -- nabu_search similar_to: the semantic-neighbors lane (P93-5) -----------

    def test_similar_to_without_a_vector_store_answers_the_build_note
      result = tools.call("nabu_search", { "similar_to" => "urn:d:1:1" })
      assert_includes text_of(result), "nabu embed",
                      "an unconfigured lane answers the honest build hint, never an error"
    end

    def test_similar_to_serves_banded_neighbors_from_the_store
      skip "sqlite-vec extension not installed on this box" \
        unless File.exist?(Nabu::Query::Similar.extension_path)

      doc = make_document(urn: "urn:d:sim", language: "grc")
      make_passage(doc, urn: "urn:d:sim:1", text: "μῆνιν ἄειδε", sequence: 0)
      make_passage(doc, urn: "urn:d:sim:2", text: "μῆνιν οὐλομένην", sequence: 1)
      vectors = Sequel.sqlite
      begin
        Nabu::Embed.ensure_schema!(vectors)
        vectors[Nabu::Embed::META_TABLE].insert(model: Nabu::Embed::MODEL, dim: 4, encoding: "i8",
                                                worker_version: "test",
                                                updated_at: Time.now.utc.iso8601)
        { "urn:d:sim:1" => [127, 0, 0, 0], "urn:d:sim:2" => [126, 9, 0, 0] }.each do |urn, values|
          vectors[Nabu::Embed::VECTORS_TABLE].insert(
            model: Nabu::Embed::MODEL, urn: urn, language: "grc",
            text_sha: "sha-#{urn}", vec: Sequel.blob(values.pack("c*"))
          )
        end

        result = tools(vectors: vectors).call("nabu_search", { "similar_to" => "urn:d:sim:1" })
        body = payload(result)
        assert_equal "urn:d:sim:1", body.fetch("anchor")
        assert_equal Nabu::Embed::MODEL, body.fetch("model")
        assert_equal([%w[urn:d:sim:2 close]],
                     body.fetch("results").map { |row| [row.fetch("urn"), row.fetch("band")] })
        assert_equal ["perseus"], body.fetch("results").map { |row| row.fetch("source") },
                     "the similar lane carries the source slug like every text row"
        assert_match(/never a curated alignment/, body.fetch("note"))
      ensure
        vectors.disconnect
      end
    end

    def test_similar_to_honors_lang_against_the_anchors_language
      doc = make_document(urn: "urn:d:sim", language: "grc")
      make_passage(doc, urn: "urn:d:sim:1", text: "μῆνιν ἄειδε", sequence: 0)
      vectors = Sequel.sqlite
      begin
        Nabu::Embed.ensure_schema!(vectors)
        vectors[Nabu::Embed::META_TABLE].insert(model: Nabu::Embed::MODEL, dim: 4, encoding: "i8",
                                                worker_version: "test",
                                                updated_at: Time.now.utc.iso8601)
        vectors[Nabu::Embed::VECTORS_TABLE].insert(
          model: Nabu::Embed::MODEL, urn: "urn:d:sim:1", language: "grc",
          text_sha: "sha", vec: Sequel.blob([127, 0, 0, 0].pack("c*"))
        )

        result = tools(vectors: vectors).call("nabu_search", { "similar_to" => "urn:d:sim:1", "lang" => "lat" })
        assert_equal false, result.fetch(:isError)
        assert_match(/same-language only.*grc/m, text_of(result),
                     "a lang the anchor does not carry is answered honestly, never dropped into a grc page")
      ensure
        vectors.disconnect
      end
    end

    def test_similar_to_rejects_a_composed_query
      error = assert_raises(Nabu::MCP::Tools::InvalidArguments) do
        tools.call("nabu_search", { "similar_to" => "urn:x", "query" => "μηνιν" })
      end
      assert_match(/replaces query/, error.message)
    end

    # -- nabu_search words: the Tibetan word-grain filter (P54-4) --------------
    # Same discriminating pair as the query-layer tests: the syllable
    # sequence རབ་སྟོན once as a true word and once as an accidental run
    # across the གསུང་རབ | སྟོན་པ word boundary. The payload contract is
    # ADDITIVE: no key without the flag; a present-only word_grain marker
    # when the filter ran; a present-only word_grain_note when it degraded.

    def tibetan_seam
      Nabu::TibetanWords.load(Nabu::TestSupport.fixtures("nabu-data"))
    end

    def seed_tibetan_pair
      doc = make_document(urn: "urn:d:xct", title: "Buston", language: "xct")
      make_passage(doc, urn: "urn:d:xct:word", text: "རབ་སྟོན།", sequence: 0, language: "xct")
      make_passage(doc, urn: "urn:d:xct:run", text: "གསུང་རབ་སྟོན་པ།", sequence: 1, language: "xct")
      rebuild!
    end

    def test_search_words_filters_and_marks_the_payload_additively
      seed_tibetan_pair
      rig = tools(tibetan_words: tibetan_seam)

      plain = payload(rig.call("nabu_search", { "query" => "རབ་སྟོན" }))
      assert_equal 2, plain.fetch("matches").size
      refute plain.key?("word_grain"), "the frozen payload gains no key without the flag"
      refute plain.key?("word_grain_note")

      filtered = payload(rig.call("nabu_search", { "query" => "རབ་སྟོན", "words" => true }))
      assert_equal(%w[urn:d:xct:word], filtered.fetch("matches").map { |hit| hit.fetch("urn") },
                   "the accidental cross-boundary run is simply absent")
      assert filtered.fetch("word_grain"), "present-only marker: the filter ran"
      refute filtered.key?("word_grain_note")
    end

    def test_search_words_degrades_with_a_note_when_the_module_is_absent
      seed_tibetan_pair
      reply = payload(tools.call("nabu_search", { "query" => "རབ་སྟོན", "words" => true }))
      assert_equal 2, reply.fetch("matches").size, "plain results — degraded, never an error"
      assert_equal "word-grain: nabu-data module not synced — run: nabu sync nabu-data",
                   reply.fetch("word_grain_note")
      refute reply.key?("word_grain")
    end

    def test_search_words_degrades_for_a_non_tibetan_query
      seed_corpus
      reply = payload(tools.call("nabu_search", { "query" => "μηνιν", "words" => true }))
      refute_empty reply.fetch("matches"), "plain results ride through"
      assert_equal "word-grain: only for Tibetan-script queries", reply.fetch("word_grain_note")
      refute reply.key?("word_grain")
    end

    def test_search_words_refuses_lemma_and_near_composition
      seed_corpus
      assert_raises(Nabu::MCP::Tools::InvalidArguments) do
        call("nabu_search", { "lemma" => "λέγω", "words" => true })
      end
      assert_raises(Nabu::MCP::Tools::InvalidArguments) do
        call("nabu_search", { "query" => "μηνιν", "near" => "θεα", "words" => true })
      end
    end

    def test_search_lemma_mode_finds_inflected_attestations
      doc = make_document(urn: "urn:d:tb", title: "Treebank")
      make_passage(doc, urn: "urn:d:tb:1", text: "σὺ δὲ εἶπας.", sequence: 0,
                        lemmas: [%w[λέγω εἶπας]])
      rebuild!

      hits = payload(call("nabu_search", { "lemma" => "λέγω" })).fetch("matches")
      assert_equal(%w[urn:d:tb:1], hits.map { |hit| hit.fetch("urn") })
      assert_equal "λέγω", hits.first.fetch("lemma")
      assert_equal "εἶπας", hits.first.fetch("surface_forms")
      assert_equal "open", hits.first.fetch("license_class")
      refute hits.first.key?("passage_license_class"), "the passage's class is named only where it differs"
      assert_equal "σὺ δὲ ⟪εἶπας⟫.", hits.first.fetch("snippet"), "the token carrying the lemma, bracketed"
    end

    # A lemma layer's row (Store::LemmaLayers) carries the licence of the
    # source that asserted it: a research_private layer's lemma on an open
    # passage is withheld by default like any restricted row, and an nc
    # layer's never answers an open-only search.
    def test_search_lemma_withholds_a_layer_row_by_its_own_licence
      nc = Nabu::Store::Source.create(slug: "layer-nc", name: "NC layer", adapter_class: "TestAdapter",
                                      license_class: "nc")
      doc = make_document(urn: "urn:d:sc", title: "Dhammapada", language: "pli")
      passage = make_passage(doc, urn: "urn:d:sc:1", text: "Appamādo amatapadaṁ,", sequence: 0, language: "pli")
      other = make_passage(doc, urn: "urn:d:sc:2", text: "Pamādo maccuno padaṁ", sequence: 1, language: "pli")
      rebuild!
      LemmaLayerRows.plant(@fulltext, passage, lemma: "appamāda", form: "Appamādo", layer: nc)
      LemmaLayerRows.plant(@fulltext, other, lemma: "pamāda", form: "Pamādo", layer: @private)

      hits = payload(call("nabu_search", { "lemma" => "appamāda" })).fetch("matches")
      assert_equal([%w[urn:d:sc:1 nc]], hits.map { |hit| hit.values_at("urn", "license_class") })
      assert_equal "open", hits.first["passage_license_class"],
                   "a layer row stricter than its passage names the passage's own class beside its own"
      open_only = payload(call("nabu_search", { "lemma" => "appamāda", "license" => "open" }))
      assert_empty open_only.fetch("matches", [])
      assert_empty payload(call("nabu_search", { "lemma" => "pamāda" })).fetch("matches", []),
                   "a research_private layer row is withheld though its passage is open"
      shown = payload(call("nabu_search", { "lemma" => "pamāda", "include_restricted" => true })).fetch("matches")
      assert_equal([%w[urn:d:sc:2 research_private]], shown.map { |hit| hit.values_at("urn", "license_class") })
    end

    # The count mode screens the layer rows by their own class like the
    # page: a research_private layer's lemma on an open passage is not
    # counted by default, and a passage the open text itself lemmatizes is
    # — also where the private layer lemmatizes it too.
    def test_search_lemma_count_screens_a_layer_row_by_its_own_licence
      doc = make_document(urn: "urn:d:sc", title: "Dhammapada", language: "pli")
      layered = make_passage(doc, urn: "urn:d:sc:1", text: "Pamādo maccuno padaṁ", sequence: 0, language: "pli")
      both = make_passage(doc, urn: "urn:d:sc:2", text: "pamādo", sequence: 1, language: "pli",
                               lemmas: [%w[pamāda pamādo]])
      rebuild!
      LemmaLayerRows.plant(@fulltext, layered, lemma: "pamāda", form: "Pamādo", layer: @private)
      LemmaLayerRows.plant(@fulltext, both, lemma: "pamāda", form: "pamādo", layer: @private)

      assert_equal 1, payload(call("nabu_search", { "lemma" => "pamāda", "count" => true })).fetch("count"),
                   "the private layer's rows are held out of the count; the open passage's own row is not"
      assert_equal 2, payload(call("nabu_search", { "lemma" => "pamāda", "count" => true,
                                                    "include_restricted" => true })).fetch("count")
      hits = payload(call("nabu_search", { "lemma" => "pamāda" })).fetch("matches")
      assert_equal([%w[urn:d:sc:2 open]], hits.map { |hit| hit.values_at("urn", "license_class") },
                   "the page shows the passage by its own open row")
    end

    def test_search_lemma_hits_carry_their_dictionary_gloss
      doc = make_document(urn: "urn:d:tb", title: "Treebank")
      make_passage(doc, urn: "urn:d:tb:1", text: "σὺ δὲ εἶπας.", sequence: 0,
                        lemmas: [%w[λέγω εἶπας]])
      rebuild!
      shelf = Nabu::Store::Dictionary.create(source_id: @open.id, slug: "lsj",
                                             title: "LSJ", language: "grc")
      Nabu::Store::DictionaryEntry.create(
        dictionary_id: shelf.id, urn: "urn:nabu:dict:lsj:n1", entry_id: "n1",
        key_raw: "le/gw", headword: "λέγω", headword_folded: "λεγω",
        gloss: "say, speak", body: "…", content_sha256: "x", revision: 1, withdrawn: false
      )

      hits = payload(call("nabu_search", { "lemma" => "λέγω" })).fetch("matches")
      assert_equal "say, speak", hits.first.fetch("gloss")
    end

    def test_search_requires_exactly_one_of_query_and_lemma
      seed_corpus
      assert_raises(Nabu::MCP::Tools::InvalidArguments) { call("nabu_search", {}) }
      assert_raises(Nabu::MCP::Tools::InvalidArguments) do
        call("nabu_search", { "query" => "a", "lemma" => "b" })
      end
    end

    # -- nabu_search: morph facets (P13-6) -------------------------------------

    def test_search_morph_filters_lemma_hits_and_shows_evidence
      doc = make_document(urn: "urn:d:tb", title: "Treebank")
      make_passage(doc, urn: "urn:d:tb:1", text: "τοῖς λόγοις", sequence: 0, tokens: [
                     { "lemma" => "λόγος", "form" => "λόγοις", "feats" => "Case=Dat|Number=Plur" }
                   ])
      make_passage(doc, urn: "urn:d:tb:2", text: "ὁ λόγος", sequence: 1, tokens: [
                     { "lemma" => "λόγος", "form" => "λόγος", "feats" => "Case=Nom|Number=Sing" }
                   ])
      rebuild!

      hits = payload(call("nabu_search", { "lemma" => "λόγος", "morph" => "case=dat,number=pl" }))
             .fetch("matches")
      assert_equal(%w[urn:d:tb:1], hits.map { |hit| hit.fetch("urn") })
      assert_equal "λόγοις", hits.first.fetch("surface_forms")
      assert_equal "number=plur|case=dat", hits.first.fetch("morph")
    end

    # GLAUx-shaped tokens carry only the AGDT `postag`; the same morph
    # vocabulary reaches them through the façade's AGDT decoder.
    def test_search_morph_decodes_agdt_postag_tokens
      doc = make_document(urn: "urn:d:glaux", title: "GLAUx")
      make_passage(doc, urn: "urn:d:glaux:1", text: "τέρψας", sequence: 0, tokens: [
                     { "lemma" => "τέρπω", "form" => "τέρψας", "postag" => "v-sapamn-" }
                   ])
      make_passage(doc, urn: "urn:d:glaux:2", text: "τέρπει", sequence: 1, tokens: [
                     { "lemma" => "τέρπω", "form" => "τέρπει", "postag" => "v3spia---" }
                   ])
      rebuild!

      hits = payload(call("nabu_search", { "lemma" => "τέρπω", "morph" => "mood=part,case=nom" }))
             .fetch("matches")
      assert_equal(%w[urn:d:glaux:1], hits.map { |hit| hit.fetch("urn") })
      assert_equal "number=sing|gender=masc|case=nom|tense=aor|mood=part|voice=act",
                   hits.first.fetch("morph")
      guide = text_of(call("nabu_search", { "help" => true }))
      morph = guide[/^- morph \(.*$/]
      assert_match(/AGDT/, morph, "the tool's guide names the decoded tagset")
    end

    # BHSA-shaped tokens (real fixture shapes: Dan 2:4 יְדַבְּרוּ "speak",
    # Hag 2:5 דָּבָר "word" — one consonantal lexeme key) under the bhsa
    # slug: `gloss` splits the homograph, composes with `morph`, and every
    # lemma hit carries the token gloss.
    def test_search_gloss_filters_and_lemma_hits_carry_token_gloss
      bhsa = Nabu::Store::Source.create(slug: "bhsa", name: "BHSA", adapter_class: "TestAdapter",
                                        license_class: "nc")
      doc = make_document(source: bhsa, urn: "urn:nabu:bhsa:dan", title: "Daniel", language: "hbo")
      make_passage(doc, urn: "urn:nabu:bhsa:dan:2.4", text: "יְדַבְּר֧וּ", sequence: 0, language: "hbo", tokens: [
                     { "form" => "יְדַבְּר֧וּ", "lex_utf8" => "דבר", "gloss" => "speak", "vs" => "piel",
                       "vt" => "wayq", "gn" => "m", "nu" => "pl", "ps" => "p3", "st" => "NA" }
                   ])
      make_passage(doc, urn: "urn:nabu:bhsa:hag:2.5", text: "דָּבָ֞ר", sequence: 1, language: "hbo", tokens: [
                     { "form" => "דָּבָ֞ר", "lex_utf8" => "דבר", "gloss" => "word", "vs" => "NA", "vt" => "NA",
                       "gn" => "m", "nu" => "sg", "ps" => "NA", "st" => "a" }
                   ])
      rebuild!

      args = { "lemma" => "דבר", "include_restricted" => true }
      plain = payload(call("nabu_search", args)).fetch("matches")
      assert_equal(%w[speak word], plain.map { |hit| hit.fetch("token_gloss") })
      word = payload(call("nabu_search", args.merge("gloss" => "word"))).fetch("matches")
      assert_equal(%w[urn:nabu:bhsa:hag:2.5], word.map { |hit| hit.fetch("urn") })
      verb = payload(call("nabu_search", args.merge("gloss" => "speak", "morph" => "conjugation=wayq")))
             .fetch("matches")
      assert_equal(%w[urn:nabu:bhsa:dan:2.4], verb.map { |hit| hit.fetch("urn") })
      assert_match "stem=piel", verb.first.fetch("morph")
      assert_raises(Nabu::MCP::Tools::InvalidArguments) { call("nabu_search", { "query" => "x", "gloss" => "word" }) }
      assert_raises(Nabu::MCP::Tools::InvalidArguments) do
        call("nabu_search", args.merge("gloss" => "word", "near" => "x"))
      end
    end

    def test_search_morph_requires_lemma
      seed_corpus
      assert_raises(Nabu::MCP::Tools::InvalidArguments) do
        call("nabu_search", { "query" => "μηνιν", "morph" => "case=dat" })
      end
    end

    # Morphology with no lemma and no query walks one language (or one
    # source): the command line's `search --morph … --lang …`, one code path.
    def test_search_morph_without_lemma_walks_one_language
      doc = make_document(urn: "urn:d:tb", title: "Treebank")
      make_passage(doc, urn: "urn:d:tb:1", text: "τοῖς λόγοις", sequence: 0, tokens: [
                     { "lemma" => "ὁ", "form" => "τοῖς", "feats" => "Case=Dat|Number=Plur" },
                     { "lemma" => "λόγος", "form" => "λόγοις", "feats" => "Case=Dat|Number=Plur" }
                   ])
      make_passage(doc, urn: "urn:d:tb:2", text: "ὁ λόγος", sequence: 1, tokens: [
                     { "lemma" => "λόγος", "form" => "λόγος", "feats" => "Case=Nom|Number=Sing" }
                   ])
      rebuild!

      hits = payload(call("nabu_search", { "morph" => "case=dat,number=pl", "lang" => "grc" })).fetch("matches")
      assert_equal(%w[urn:d:tb:1], hits.map { |hit| hit.fetch("urn") })
      assert_equal "τοῖς, λόγοις", hits.first.fetch("surface_forms")
      count = call("nabu_search", { "morph" => "case=dat", "lang" => "grc", "count" => true })
      assert_match(/\b1\b/, count[:content].first[:text])
      assert_raises(Nabu::MCP::Tools::InvalidArguments) { call("nabu_search", { "morph" => "case=dat" }) }
    end

    # The token query: the command line's `search --tokens … --lang …`, one
    # code path — the matched words marked in the snippet, their analyses in
    # `words`, the total with count; a pattern with an unknown name, no
    # scope or an argument of another lane is refused in a sentence.
    def test_search_tokens_walks_the_annotation_word_by_word
      doc = make_document(urn: "urn:d:tb", title: "Treebank")
      make_passage(doc, urn: "urn:d:tb:1", text: "τοῖς λόγοις", sequence: 0, tokens: [
                     { "lemma" => "ὁ", "form" => "τοῖς", "upos" => "DET", "feats" => "Case=Dat|Number=Plur" },
                     { "lemma" => "λόγος", "form" => "λόγοις", "upos" => "NOUN", "feats" => "Case=Dat|Number=Plur" }
                   ])
      make_passage(doc, urn: "urn:d:tb:2", text: "ὁ λόγος", sequence: 1, tokens: [
                     { "lemma" => "ὁ", "form" => "ὁ", "upos" => "DET", "feats" => "Case=Nom|Number=Sing" },
                     { "lemma" => "λόγος", "form" => "λόγος", "upos" => "NOUN", "feats" => "Case=Nom|Number=Sing" }
                   ])
      rebuild!

      answer = payload(call("nabu_search", { "tokens" => '[pos="DET"] [case="dat"]', "lang" => "grc" }))
      assert_equal 1, answer.fetch("matches").size
      hit = answer.fetch("matches").first
      assert_equal "urn:d:tb:1", hit.fetch("urn")
      assert_equal "⟪τοῖς λόγοις⟫", hit.fetch("snippet")
      refute hit.key?("ref"), "no reference stored, none invented"
      assert_equal(%w[ὁ λόγος], hit.fetch("words").map { |word| word.fetch("lemma") })
      assert_equal "NOUN", hit.fetch("words").last.fetch("pos")
      total = payload(call("nabu_search", { "tokens" => '[pos="NOUN"]', "lang" => "grc", "count" => true }))
      assert_equal [2, 2, true], total.values_at("count", "passages", "complete")

      error = assert_raises(Nabu::MCP::Tools::InvalidArguments) do
        call("nabu_search", { "tokens" => '[kase="dat"]', "lang" => "grc" })
      end
      assert_match(/unknown attribute "kase".*\bcase\b/, error.message)
      assert_raises(Nabu::MCP::Tools::InvalidArguments) { call("nabu_search", { "tokens" => '[pos="DET"]' }) }
      error = assert_raises(Nabu::MCP::Tools::InvalidArguments) do
        call("nabu_search", { "tokens" => '[pos="DET"]', "lang" => "grc", "near" => "λόγος" })
      end
      assert_match(/not near/, error.message)
    end

    def test_search_malformed_morph_is_invalid_arguments
      doc = make_document(urn: "urn:d:tb", title: "Treebank")
      make_passage(doc, urn: "urn:d:tb:1", text: "x", sequence: 0, lemmas: [%w[λέγω εἶπας]])
      rebuild!
      assert_raises(Nabu::MCP::Tools::InvalidArguments) do
        call("nabu_search", { "lemma" => "λέγω", "morph" => "case" })
      end
    end

    # -- nabu_search: the meter facet (P45-5) -----------------------------------

    def seed_meter_corpus!
      doc = make_document(urn: "urn:m:1", title: "Aeneid", language: "lat")
      make_passage(doc, urn: "urn:m:1:1", text: "arma uirumque cano", sequence: 0, language: "lat")
      make_passage(doc, urn: "urn:m:1:2", text: "arma alia linea", sequence: 1, language: "lat")
      Nabu::Store::Enrichment.write!(
        @catalog, passage_id: @catalog[:passages].where(urn: "urn:m:1:1").get(:id),
                  kind: "meter", model: "pedecerto", model_version: "test",
                  payload: { "meter" => "H", "pattern" => "DSDS" }
      )
      rebuild!
    end

    def test_search_meter_filters_hits_and_notes_its_source
      seed_meter_corpus!
      body = payload(call("nabu_search", { "query" => "arma", "meter" => "H" }))
      assert_equal(%w[urn:m:1:1], body.fetch("matches").map { |hit| hit.fetch("urn") },
                   "only the passage carrying a matching meter enrichment survives")
      assert_match(/meter: pedecerto enrichments/, body.fetch("note"),
                   "the meter facet names its source layer in the note")
    end

    def test_search_meter_empty_layer_explains_itself
      doc = make_document(urn: "urn:m:1", title: "Aeneid", language: "lat")
      make_passage(doc, urn: "urn:m:1:1", text: "arma uirumque cano", sequence: 0, language: "lat")
      rebuild!
      body = payload(call("nabu_search", { "query" => "arma", "meter" => "H" }))
      assert_empty body.fetch("matches")
      assert_match(/holds no meter enrichments/, body.fetch("note"),
                   "no meter data explains itself — never a silent zero")
    end

    def test_search_meter_does_not_compose_with_lemma_or_near
      seed_meter_corpus!
      assert_raises(Nabu::MCP::Tools::InvalidArguments) do
        call("nabu_search", { "lemma" => "arma", "meter" => "H" })
      end
      assert_raises(Nabu::MCP::Tools::InvalidArguments) do
        call("nabu_search", { "query" => "arma", "near" => "cano", "meter" => "H" })
      end
    end

    def test_search_schema_documents_the_meter_params
      properties = Nabu::MCP::Tools::SEARCH_SCHEMA.fetch(:properties)
      assert properties.key?(:meter), "the meter param is schema-documented"
      assert properties.key?(:meter_pattern), "the meter_pattern param is schema-documented"
    end

    # -- nabu_search: the lect filter (P57-4) ------------------------------------

    def lects
      @lects ||= Nabu::Lects.load(Nabu::TestSupport.fixtures("nabu-lects"),
                                  overrides_path: File.join(Nabu::Config::PROJECT_ROOT, "config",
                                                            "lect_overrides.yml"))
    end

    def seed_lect_corpus!
      lat = Nabu::Store::Source.create(slug: "perseus-latin", name: "Perseus Latin",
                                       adapter_class: "TestAdapter", license_class: "open")
      med = make_document(source: lat, urn: "urn:d:lamed", language: "la-med")
      make_passage(med, urn: "urn:d:lamed:1", text: "libertas", sequence: 0, language: "la-med")
      grc = make_document(urn: "urn:d:grc", language: "grc")
      make_passage(grc, urn: "urn:d:grc:1", text: "libertas", sequence: 0, language: "grc")
      rebuild!
    end

    def test_search_lect_filters_hits_to_the_resolved_lect
      seed_lect_corpus!
      body = payload(tools(lects: lects).call("nabu_search", { "query" => "libertas", "lect" => "lat" }))
      assert_equal(%w[urn:d:lamed:1], body.fetch("matches").map { |hit| hit.fetch("urn") },
                   "la-med resolves under the lat anchor; grc does not")
    end

    def test_search_lect_without_nabu_lects_synced_is_invalid_arguments
      seed_lect_corpus!
      error = assert_raises(Nabu::MCP::Tools::InvalidArguments) do
        call("nabu_search", { "query" => "libertas", "lect" => "lat" })
      end
      assert_match(/nabu-lects module not synced/, error.message)
    end

    # P59-3: nabu_parallels gains the same lect candidate filter, through
    # the shared Query::LectFilter dispatch (here the pairs path — no
    # materialization in this corpus).
    def test_parallels_lect_scopes_candidates
      lat = Nabu::Store::Source.create(slug: "perseus-latin", name: "Perseus Latin",
                                       adapter_class: "TestAdapter", license_class: "open")
      anchor = make_document(source: lat, urn: "urn:d:anchor", language: "la-med")
      make_passage(anchor, urn: "urn:d:anchor:1", text: "arma virumque cano troiae qui primus ab oris",
                           sequence: 0, language: "la-med")
      quoter = make_document(source: lat, urn: "urn:d:quoter", language: "la-med")
      make_passage(quoter, urn: "urn:d:quoter:1", text: "dicit arma virumque cano troiae qui primus",
                           sequence: 0, language: "la-med")
      off = make_document(urn: "urn:d:offgrc", language: "grc")
      make_passage(off, urn: "urn:d:offgrc:1", text: "arma virumque cano troiae qui primus ab",
                        sequence: 0, language: "grc")
      rebuild!

      body = payload(tools(lects: lects).call("nabu_parallels", { "urn" => "urn:d:anchor:1",
                                                                  "lect" => "lat:med" }))
      assert_equal %w[urn:d:quoter:1], body.fetch("hits").map { |hit| hit.fetch("urn") },
                   "only the la-med candidate resolves under lat:med"

      error = assert_raises(Nabu::MCP::Tools::InvalidArguments) do
        call("nabu_parallels", { "urn" => "urn:d:anchor:1", "lect" => "lat:med" })
      end
      assert_match(/nabu-lects module not synced/, error.message)
    end

    # The lect filter composes with lemma and near (the lemma lane reads
    # the same CatalogJoin conjunct as text search).
    def test_search_lect_composes_with_lemma_and_near
      lat = Nabu::Store::Source.create(slug: "perseus-latin", name: "Perseus Latin",
                                       adapter_class: "TestAdapter", license_class: "open")
      med = make_document(source: lat, urn: "urn:d:lamed", language: "la-med")
      make_passage(med, urn: "urn:d:lamed:1", text: "libertas cano", sequence: 0, language: "la-med",
                        lemmas: [%w[libertas libertas]])
      grc = make_document(urn: "urn:d:grc", language: "grc")
      make_passage(grc, urn: "urn:d:grc:1", text: "libertas cano", sequence: 0, language: "grc",
                        lemmas: [%w[libertas libertas]])
      rebuild!
      rig = tools(lects: lects)

      lemma = payload(rig.call("nabu_search", { "lemma" => "libertas", "lect" => "lat" }))
      assert_equal(%w[urn:d:lamed:1], lemma.fetch("matches").map { |hit| hit.fetch("urn") })
      near = payload(rig.call("nabu_search", { "query" => "libertas", "near" => "cano", "lect" => "lat" }))
      assert_equal(%w[urn:d:lamed:1], near.fetch("matches").map { |hit| hit.fetch("urn") })
    end

    def test_search_schema_documents_the_lect_param
      properties = Nabu::MCP::Tools::SEARCH_SCHEMA.fetch(:properties)
      assert properties.key?(:lect), "the lect param is schema-documented (additive to the frozen contract)"
    end

    # -- nabu_search: proximity (near/window) -----------------------------------

    def test_search_near_keeps_only_the_close_pair_both_terms_highlighted
      doc = make_document(urn: "urn:d:jn", title: "John")
      make_passage(doc, urn: "urn:d:jn:1", text: "θεὸς ἦν ὁ λόγος", sequence: 0)
      make_passage(doc, urn: "urn:d:jn:2",
                        text: "λόγος μὲν οὖν ἐστιν ἀρχὴ πάντων καὶ τέλος ὁ θεός", sequence: 1)
      rebuild!

      hits = payload(call("nabu_search", { "query" => "λόγος", "near" => "θεός", "window" => 3 })).fetch("matches")
      assert_equal(%w[urn:d:jn:1], hits.map { |hit| hit.fetch("urn") })
      snippet = hits.first.fetch("snippet")
      # P40-w: the proximity snippet brackets both terms in the STORED (accented)
      # text now, not the folded θεοσ/λογοσ search skeleton the FTS snippet gave.
      assert_includes snippet, "⟪θεὸς⟫"
      assert_includes snippet, "⟪λόγος⟫", "both proximity terms are bracketed in the stored-text snippet"
    end

    def test_search_near_expands_a_lemma_anchor_to_surface_forms
      doc = make_document(urn: "urn:d:lxx", title: "LXX")
      make_passage(doc, urn: "urn:d:lxx:1", text: "καὶ εἶπε κύριος", sequence: 0,
                        lemmas: [%w[λέγω εἶπε], %w[κύριος κύριος]])
      rebuild!

      hits = payload(call("nabu_search", { "lemma" => "λέγω", "near" => "κύριος", "window" => 2 })).fetch("matches")
      assert_equal(%w[urn:d:lxx:1], hits.map { |hit| hit.fetch("urn") },
                   "the suppletive aorist εἶπε counts as λέγω near κύριος")
    end

    def test_search_near_does_not_compose_with_morph
      doc = make_document(urn: "urn:d:tb", title: "Treebank")
      make_passage(doc, urn: "urn:d:tb:1", text: "x", sequence: 0, lemmas: [%w[λέγω εἶπας]])
      rebuild!
      assert_raises(Nabu::MCP::Tools::InvalidArguments) do
        call("nabu_search", { "lemma" => "λέγω", "near" => "κύριος", "morph" => "case=nom" })
      end
    end

    def test_search_rejects_an_unknown_license_class
      seed_corpus
      error = assert_raises(Nabu::MCP::Tools::InvalidArguments) do
        call("nabu_search", { "query" => "μηνιν", "license" => "copyleft" })
      end
      assert_match(/open/, error.message, "the message teaches the valid classes")
    end

    # -- nabu_search timeline (P15-2) -----------------------------------

    def test_search_from_to_filters_by_date
      a = make_document(urn: "urn:nabu:ddbdp:a")
      make_passage(a, urn: "urn:nabu:ddbdp:a:1", text: "στρατηγος", sequence: 0)
      b = make_document(urn: "urn:nabu:ddbdp:b")
      make_passage(b, urn: "urn:nabu:ddbdp:b:1", text: "στρατηγος", sequence: 0)
      @catalog[:document_axes].insert(document_id: a.id, not_before: -113, not_after: -113,
                                      place_name: "Oxyrhynchus", axis_source: "hgv")
      @catalog[:document_axes].insert(document_id: b.id, not_before: 591, not_after: 602,
                                      place_name: "Arsinoites", axis_source: "hgv")
      rebuild!

      urns = payload(call("nabu_search", { "query" => "στρατηγος", "from" => -300, "to" => -30 }))
             .fetch("matches").map { |h| h.fetch("urn") }
      assert_equal %w[urn:nabu:ddbdp:a:1], urns
      places = payload(call("nabu_search", { "query" => "στρατηγος", "place" => "oxyrhynch%" }))
               .fetch("matches").map { |h| h.fetch("urn") }
      assert_equal %w[urn:nabu:ddbdp:a:1], places
    end

    # Two documents attesting λέγω (the UD grc PROIEL attestations εἶπας /
    # λέγειν), one dated 450–400 BCE by composition, one 101–200 CE by its
    # artifact date; the second carries the funerary kind and the latn
    # script claim.
    def seed_dated_lemma_corpus
      old = make_document(urn: "urn:d:old", title: "Old")
      make_passage(old, urn: "urn:d:old:1", text: "σὺ δὲ εἶπας κύριε", sequence: 0, lemmas: [%w[λέγω εἶπας]])
      @catalog[:document_axes].insert(document_id: old.id, not_before: -450, not_after: -400,
                                      date_class: "composition", axis_source: "test")
      young = make_document(urn: "urn:d:young", title: "Young")
      make_passage(young, urn: "urn:d:young:1", text: "λέγειν κύριε", sequence: 0, lemmas: [%w[λέγω λέγειν]])
      @catalog[:document_axes].insert(document_id: young.id, not_before: 101, not_after: 200,
                                      axis_source: "test", place_name: "Oxyrhynchus")
      @catalog[:document_facets].insert(document_id: young.id, facet: "kind", value: "funerary/epitaph")
      @catalog[:document_facets].insert(document_id: young.id, facet: "lect", value: "grc~latn")
      rebuild!
    end

    def lemma_urns(arguments)
      payload(call("nabu_search", arguments)).fetch("matches").map { |hit| hit.fetch("urn") }
    end

    def test_search_date_and_place_compose_with_lemma_and_near
      seed_dated_lemma_corpus
      assert_equal %w[urn:d:old:1], lemma_urns({ "lemma" => "λέγω", "from" => -500, "to" => -300 })
      assert_equal %w[urn:d:young:1], lemma_urns({ "lemma" => "λέγω", "century" => 2 })
      assert_equal %w[urn:d:young:1], lemma_urns({ "lemma" => "λέγω", "place" => "oxyrhynch%" })
      assert_equal %w[urn:d:old:1], lemma_urns({ "lemma" => "λέγω", "near" => "κύριε", "to" => -1 })
    end

    # Beside seed_dated_lemma_corpus: two texts "not after 325 CE" (one
    # bound), one of them under the held-out research_private class.
    def seed_one_bound_texts
      seed_dated_lemma_corpus
      [[@open, "urn:d:pg"], [@private, "urn:d:pgpriv"]].each do |source, urn|
        doc = make_document(source: source, urn: urn, title: urn)
        make_passage(doc, urn: "#{urn}:1", text: "λέγειν κύριε", sequence: 0, lemmas: [%w[λέγω λέγειν]])
        @catalog[:document_axes].insert(document_id: doc.id, not_before: nil, not_after: 325,
                                        date_class: "composition", axis_source: "test")
      end
      rebuild!
    end

    def test_the_tools_report_what_a_window_left_out
      seed_one_bound_texts
      window = { "from" => -500, "to" => -300 }
      [["nabu_search", { "query" => "κυριε" }], ["nabu_search", { "lemma" => "λέγω" }],
       ["nabu_search", { "query" => "κυριε", "count" => true }], ["nabu_concord", { "query" => "κυριε" }],
       ["nabu_concord", { "lemma" => "λέγω" }]].each do |tool, arguments|
        body = payload(call(tool, arguments.merge(window)))
        assert_equal 1, body.fetch("window_left_out"), "#{tool} #{arguments}: the held-out class is not counted"
        assert_match(/1 document left out: dated only "not after"/, body.fetch("note"), tool)
        opted = payload(call(tool, arguments.merge(window, "include_restricted" => true)))
        assert_equal 2, opted.fetch("window_left_out"), "#{tool} #{arguments} with the restricted classes"
      end
      body = payload(call("nabu_search", { "query" => "κυριε", "from" => 300, "to" => 400 }))
      refute body.key?("window_left_out"), "the window reaches 325: nothing left out, no key"
      body = payload(call("nabu_search", { "query" => "κυριε", "from" => -500, "to" => -300, "license" => "nc" }))
      refute body.key?("window_left_out"), "the count reads the page's licence"
    end

    def test_search_lemma_count_honors_the_date_window
      seed_dated_lemma_corpus
      body = payload(call("nabu_search", { "lemma" => "λέγω", "from" => -500, "to" => -300, "count" => true }))
      assert_equal 1, body.fetch("count")
    end

    def test_search_lemma_sort_date_serves_the_oldest_first_with_its_date
      seed_dated_lemma_corpus
      body = payload(call("nabu_search", { "lemma" => "λέγω", "sort" => "date" }))
      matches = body.fetch("matches")
      assert_equal(%w[urn:d:old:1 urn:d:young:1], matches.map { |hit| hit.fetch("urn") })
      assert_equal({ "span" => "450–400 BCE", "basis" => "composition", "basis_label" => "composition",
                     "century" => "5th c. BCE",
                     "not_before" => -450, "not_after" => -400 },
                   matches.first.fetch("date"))
      assert_equal "artifact", matches.last.fetch("date").fetch("basis")
      assert_match(/sorted by date, oldest first/, body.fetch("note"))
    end

    def test_search_sort_is_refused_outside_a_lemma_page
      seed_dated_lemma_corpus
      [{ "query" => "κύριε", "sort" => "date" }, { "lemma" => "λέγω", "near" => "κύριε", "sort" => "date" },
       { "lemma" => "λέγω", "count" => true, "sort" => "date" }].each do |arguments|
        error = assert_raises(Nabu::MCP::Tools::InvalidArguments, arguments.inspect) do
          call("nabu_search", arguments)
        end
        assert_match(/sort/, error.message)
      end
    end

    # -- nabu_search date_basis (P123-4, CLI --date-basis parity) -------

    # Three dated documents sharing a term: a (NULL class = artifact), b
    # (composition), c (edition).
    def seed_classed_corpus!
      { "a" => [-113, nil], "b" => [-400, "composition"], "c" => [1890, "edition"] }.each do |key, (year, klass)|
        doc = make_document(urn: "urn:db:#{key}")
        make_passage(doc, urn: "urn:db:#{key}:1", text: "στρατηγος", sequence: 0)
        @catalog[:document_axes].insert(document_id: doc.id, not_before: year, not_after: year,
                                        axis_source: "hgv", date_class: klass)
      end
      rebuild!
    end

    def date_basis_urns(args)
      payload(call("nabu_search", { "query" => "στρατηγος" }.merge(args))).fetch("matches").map { |h| h.fetch("urn") }
    end

    def test_search_date_basis_keeps_the_named_class
      seed_classed_corpus!
      assert_equal %w[urn:db:b:1], date_basis_urns("date_basis" => "composition")
      assert_equal %w[urn:db:a:1], date_basis_urns("date_basis" => "artifact"),
                   "a NULL class is the source's own artifact date"
    end

    def test_search_date_basis_takes_a_comma_list_and_composes_with_the_window
      seed_classed_corpus!
      assert_equal %w[urn:db:a:1 urn:db:c:1], date_basis_urns("date_basis" => "artifact,edition").sort
      assert_equal %w[urn:db:a:1], date_basis_urns("date_basis" => "artifact,edition", "from" => -300, "to" => -1)
    end

    def test_search_unknown_date_basis_is_refused_naming_the_known_set
      error = assert_raises(Nabu::MCP::Tools::InvalidArguments) do
        call("nabu_search", { "query" => "x", "date_basis" => "bogus" })
      end
      assert_match(/unknown date basis "bogus"/, error.message)
      assert_match(/artifact, attributed, composition, edition, lifetime, silver/, error.message)
    end

    def test_search_date_basis_composes_with_lemma_and_near
      seed_dated_lemma_corpus
      assert_equal %w[urn:d:old:1], lemma_urns({ "lemma" => "λέγω", "date_basis" => "composition" })
      assert_equal %w[urn:d:young:1], lemma_urns({ "query" => "λέγειν", "near" => "κύριε",
                                                   "date_basis" => "artifact" })
    end

    def test_search_schema_documents_the_date_basis_param
      description = Nabu::MCP::Tools::SEARCH_SCHEMA.fetch(:properties).fetch(:date_basis).fetch(:description)
      Nabu::Query::DateBasis::KNOWN.each { |klass| assert_includes description, klass }
    end

    # -- nabu_search script + place lanes (P75 C-1/C-2 parity) ----------

    def test_search_script_filters_by_the_held_script_axis
      a = make_document(urn: "urn:s:a")
      make_passage(a, urn: "urn:s:a:1", text: "στρατηγος", sequence: 0)
      b = make_document(urn: "urn:s:b")
      make_passage(b, urn: "urn:s:b:1", text: "στρατηγος", sequence: 0)
      @catalog[:document_facets].insert(document_id: a.id, facet: "lect", value: "grc~latn")
      rebuild!

      urns = payload(call("nabu_search", { "query" => "στρατηγος", "script" => "latn" }))
             .fetch("matches").map { |h| h.fetch("urn") }
      assert_equal %w[urn:s:a:1], urns
    end

    def test_search_script_composes_with_lemma
      seed_dated_lemma_corpus
      assert_equal %w[urn:d:young:1], lemma_urns({ "lemma" => "λέγω", "script" => "latn" })
    end

    def test_search_place_identity_note_rides_the_payload
      a = make_document(urn: "urn:s:a")
      make_passage(a, urn: "urn:s:a:1", text: "στρατηγος", sequence: 0)
      @catalog[:document_axes].insert(document_id: a.id, place_ref: "tm:2810", axis_source: "hgv")
      rebuild!

      body = payload(call("nabu_search", { "query" => "στρατηγος", "place" => "tm:2810" }))
      urns = body.fetch("matches").map { |h| h.fetch("urn") }
      assert_equal %w[urn:s:a:1], urns
      assert_match(/place: tm:2810 \(identity refs\)/, body.fetch("note"),
                   "the lane note rides the free-text note, additive")
    end

    # -- nabu_search: the kind facet (P100-5, CLI parity with P99's --kind) ----

    # Three documents sharing one term, classified apart: a bare head must
    # match its whole family (funerary ⊇ funerary/epitaph), head/sub must
    # narrow to the sub, and the unclassified document falls out under
    # either — the CatalogJoin#kind_exists semantics, threaded verbatim.
    def seed_kind_corpus!
      @epitaph = make_document(urn: "urn:k:epitaph")
      make_passage(@epitaph, urn: "urn:k:epitaph:1", text: "στρατηγος", sequence: 0)
      @catalog[:document_facets].insert(document_id: @epitaph.id, facet: "kind",
                                        value: "funerary/epitaph", raw: "epitaph")
      @funerary = make_document(urn: "urn:k:funerary")
      make_passage(@funerary, urn: "urn:k:funerary:1", text: "στρατηγος", sequence: 0)
      @catalog[:document_facets].insert(document_id: @funerary.id, facet: "kind",
                                        value: "funerary")
      @letter = make_document(urn: "urn:k:letter")
      make_passage(@letter, urn: "urn:k:letter:1", text: "στρατηγος", sequence: 0)
      rebuild!
    end

    def test_search_kind_bare_head_matches_the_whole_family
      seed_kind_corpus!
      urns = payload(call("nabu_search", { "query" => "στρατηγος", "kind" => "funerary" }))
             .fetch("matches").map { |h| h.fetch("urn") }
      assert_equal %w[urn:k:epitaph:1 urn:k:funerary:1], urns.sort
    end

    def test_search_kind_head_slash_sub_narrows_to_the_sub
      seed_kind_corpus!
      urns = payload(call("nabu_search", { "query" => "στρατηγος", "kind" => "funerary/epitaph" }))
             .fetch("matches").map { |h| h.fetch("urn") }
      assert_equal %w[urn:k:epitaph:1], urns
    end

    # The owner-ruled (2026-09-18) deeper tree (P101): family matching is any-prefix, not
    # head-only — `literary/narrative` must find `literary/narrative/epic`.
    def test_search_kind_mid_level_prefix_matches_deeper_subs
      seed_kind_corpus!
      epic = make_document(urn: "urn:k:epic")
      make_passage(epic, urn: "urn:k:epic:1", text: "στρατηγος", sequence: 0)
      @catalog[:document_facets].insert(document_id: epic.id, facet: "kind",
                                        value: "literary/narrative/epic", raw: "Epics")
      rebuild!
      urns = payload(call("nabu_search", { "query" => "στρατηγος", "kind" => "literary/narrative" }))
             .fetch("matches").map { |h| h.fetch("urn") }
      assert_equal %w[urn:k:epic:1], urns
      family = payload(call("nabu_search", { "query" => "στρατηγος", "kind" => "literary" }))
               .fetch("matches").map { |h| h.fetch("urn") }
      assert_equal %w[urn:k:epic:1], family, "the bare head reaches three segments down"
    end

    # The generic facet filter (the CLI's --facet NAME=PATTERN parity): an
    # object of name → pattern, AND'd, value or ref matching, LIKE passing
    # through — threaded into the same facets hash kind already rides.
    def test_search_facets_filter_by_any_named_facet
      seed_kind_corpus!
      @catalog[:document_facets].insert(document_id: @letter.id, facet: "collection", value: "Ostraca")
      urns = payload(call("nabu_search", { "query" => "στρατηγος", "facets" => { "collection" => "ostr%" } }))
             .fetch("matches").map { |h| h.fetch("urn") }
      assert_equal %w[urn:k:letter:1], urns
      both = payload(call("nabu_search", { "query" => "στρατηγος", "facets" => { "collection" => "ostraca" },
                                           "kind" => "funerary" }))
      assert_empty both.fetch("matches", []), "facets AND with kind"
    end

    def test_search_facets_refuse_malformed
      [[], { "collection" => "" }, { "" => "x" }, { "collection" => 3 }].each do |bad|
        assert_raises(Nabu::MCP::Tools::InvalidArguments, bad.inspect) do
          call("nabu_search", { "query" => "arma", "facets" => bad })
        end
      end
    end

    def test_search_kind_and_facets_compose_with_lemma_and_near
      seed_dated_lemma_corpus
      assert_equal %w[urn:d:young:1], lemma_urns({ "lemma" => "λέγω", "kind" => "funerary" })
      assert_equal %w[urn:d:young:1], lemma_urns({ "lemma" => "λέγω", "facets" => { "kind" => "funerary%" } })
      assert_equal %w[urn:d:young:1], lemma_urns({ "query" => "λέγειν", "near" => "κύριε", "kind" => "funerary" })
      assert_empty lemma_urns({ "lemma" => "λέγω", "kind" => "letter" })
    end

    def test_search_schema_documents_the_kind_param
      properties = Nabu::MCP::Tools::SEARCH_SCHEMA.fetch(:properties)
      assert properties.key?(:kind), "the kind param is schema-documented (additive to the frozen contract)"
      description = properties.fetch(:kind).fetch(:description)
      assert_match(/family/i, description, "the schema teaches the family-prefix matching")
      assert_match(/unmapped/i, description, "the schema names the honesty buckets")
      assert_match(/unknown/i, description)
    end

    def test_search_year_zero_is_invalid
      error = assert_raises(Nabu::MCP::Tools::InvalidArguments) do
        call("nabu_search", { "query" => "x", "from" => 0 })
      end
      assert_match(/no year 0/i, error.message)
    end

    def test_unknown_tool_raises
      assert_raises(Nabu::MCP::Tools::UnknownTool) { call("nabu_frobnicate", {}) }
    end

    def test_search_truncates_at_the_limit_with_an_honest_note
      doc = make_document(urn: "urn:d:many")
      12.times { |i| make_passage(doc, urn: "urn:d:many:#{i}", text: "aurora venit", sequence: i) }
      rebuild!

      body = payload(call("nabu_search", { "query" => "aurora", "limit" => 5 }))
      assert_equal 5, body.fetch("matches").size
      assert_match(/showing 5/i, body.fetch("note"))
      assert_match(/more/i, body.fetch("note"), "the note admits more matches exist")
    end

    def test_search_limit_is_hard_capped
      doc = make_document(urn: "urn:d:many")
      60.times { |i| make_passage(doc, urn: "urn:d:many:#{i}", text: "aurora venit", sequence: i) }
      rebuild!

      body = payload(call("nabu_search", { "query" => "aurora", "limit" => 500 }))
      assert_operator body.fetch("matches").size, :<=, Nabu::MCP::Tools::SEARCH_MAX_LIMIT
    end

    def test_search_no_match_carries_a_coverage_hint
      seed_corpus
      body = payload(call("nabu_search", { "query" => "nonexistentword" }))
      assert_empty body.fetch("matches")
      coverage = body.fetch("coverage")
      assert_match(/grc/, coverage, "the hint names the corpus languages")
      assert_match(/passage/i, coverage)
    end

    # -- default exclusion of research_private/restricted ------------------------

    def test_search_hides_research_private_passages_by_default
      seed_corpus
      body = payload(call("nabu_search", { "query" => "αειδε" }))
      urns = body.fetch("matches").map { |hit| hit.fetch("urn") }
      refute_includes urns, "urn:nabu:adhoc:notes:1"
      refute_match(/μυστικον/, JSON.generate(body), "no private text leaks")
    end

    def test_search_include_restricted_opts_in
      seed_corpus
      body = payload(call("nabu_search", { "query" => "μυστικον", "include_restricted" => true }))
      assert_equal(%w[urn:nabu:adhoc:notes:1], body.fetch("matches").map { |h| h.fetch("urn") })
      assert_equal "research_private", body.fetch("matches").first.fetch("license_class")
    end

    def test_search_for_a_restricted_license_class_without_opt_in_explains_itself
      seed_corpus
      result = call("nabu_search", { "query" => "αειδε", "license" => "research_private" })
      refute result[:isError]
      assert_match(/excluded by default/i, text_of(result))
      refute_match(/μυστικον/, text_of(result))
    end

    def test_show_withholds_a_research_private_passage_by_default
      seed_corpus
      result = call("nabu_show", { "urn" => "urn:nabu:adhoc:notes:1" })
      refute result[:isError]
      assert_match(/research_private/, text_of(result), "names the class honestly")
      assert_match(/include_restricted/, text_of(result), "teaches the opt-in")
      refute_match(/μυστικον/, text_of(result), "the text itself does not leak")
    end

    def test_show_include_restricted_reveals_the_passage
      seed_corpus
      body = payload(call("nabu_show", { "urn" => "urn:nabu:adhoc:notes:1",
                                         "include_restricted" => true }))
      assert_equal "μυστικον ἄειδε σημειον", body.fetch("text")
      assert_equal "research_private", body.fetch("license_class")
    end

    # P19-4 end-to-end pin: the local-library shelf (source class
    # research_private) is MCP-excluded by default through the EXISTING
    # machinery — no shelf-specific code — while a manifest entry's explicit
    # open override serves normally with its label.
    def test_local_library_shelf_is_mcp_excluded_by_default_with_open_overrides_served
      shelf = Nabu::Store::Source.create(
        slug: "local-library", name: "Local library",
        adapter_class: "Nabu::Adapters::LocalLibrary", license_class: "research_private", enabled: true
      )
      article = make_document(source: shelf, urn: "urn:nabu:local-library:c:leskien",
                              title: "Leskien 1871", language: "deu")
      make_passage(article, urn: "urn:nabu:local-library:c:leskien:p1",
                            text: "vertraulich altbulgarischen", sequence: 0, language: "deu")
      note = make_document(source: shelf, urn: "urn:nabu:local-library:c:note",
                           title: "Open note", language: "eng", license_override: "open")
      make_passage(note, urn: "urn:nabu:local-library:c:note:1",
                         text: "offen altbulgarischen", sequence: 0, language: "eng")
      rebuild!

      urns = payload(call("nabu_search", { "query" => "altbulgarischen" }))
             .fetch("matches").map { |hit| hit.fetch("urn") }
      assert_equal %w[urn:nabu:local-library:c:note:1], urns,
                   "the shelf default hides; the explicit open entry serves"

      opted = payload(call("nabu_search", { "query" => "altbulgarischen", "include_restricted" => true }))
      classes = opted.fetch("matches").to_h { |hit| [hit.fetch("urn"), hit.fetch("license_class")] }
      assert_equal "research_private", classes.fetch("urn:nabu:local-library:c:leskien:p1")
      assert_equal "open", classes.fetch("urn:nabu:local-library:c:note:1")

      shown = call("nabu_show", { "urn" => "urn:nabu:local-library:c:leskien:p1" })
      assert_match(/research_private/, text_of(shown))
      refute_match(/vertraulich/, text_of(shown), "the shelf's text never leaks by default")
    end

    # -- P24-1: owner notes served by default, withheld with their target ---------

    def seed_note(urn:, note:, topic: "notes", tags: nil, added: "2026-07-16")
      @catalog[:urn_notes].insert(urn: urn, note: note, topic: topic, added: added,
                                  tags: tags && JSON.generate(tags),
                                  provenance: "local-notes/#{topic}.yml")
    end

    def test_show_serves_owner_notes_by_default_with_the_document_child_count
      seed_corpus
      seed_note(urn: @grc.urn, note: "Collate against the OCT.", tags: %w[collation])
      seed_note(urn: "#{@grc.urn}:1.1", note: "The invocation line.")

      body = payload(call("nabu_show", { "urn" => @grc.urn }))
      notes = body.fetch("notes")
      assert_equal(["Collate against the OCT."], notes.map { |n| n.fetch("note") })
      assert_equal %w[collation], notes.first.fetch("tags")
      assert_equal "notes", notes.first.fetch("topic")
      assert_equal 1, body.fetch("passage_note_count"), "the document counts its passage-note children"

      passage = payload(call("nabu_show", { "urn" => "#{@grc.urn}:1.1" }))
      assert_equal(["The invocation line."], passage.fetch("notes").map { |n| n.fetch("note") })
    end

    def test_show_omits_the_notes_lane_when_unnoted
      seed_corpus
      body = payload(call("nabu_show", { "urn" => @grc.urn }))
      refute body.key?("notes"), "zero-signal silence, not an empty list"
      refute body.key?("passage_note_count")
    end

    # P43-2, the credit duty: a credited source's TEXT-serving payloads carry
    # the credit line; an ordinary source's never do (no uncredited key noise).
    CREDIT = "TITUS (J. Gippert, Frankfurt) — Avesta ed. Geldner/Westergaard"

    def test_credit_line_rides_show_and_search_payloads_for_a_credited_source
      titus = Nabu::Store::Source.create(
        slug: "titus", name: "TITUS", adapter_class: "TestAdapter",
        license_class: "nc", enabled: true, credit: CREDIT
      )
      doc = make_document(source: titus, urn: "urn:nabu:titus-avestan:avest001", language: "ave")
      make_passage(doc, urn: "urn:nabu:titus-avestan:avest001:Y.0.1.a",
                        text: "frauuarāne mazdaiiasnō", sequence: 0, language: "ave")
      rebuild!

      shown = payload(call("nabu_show", { "urn" => "urn:nabu:titus-avestan:avest001:Y.0.1.a" }))
      assert_equal CREDIT, shown.fetch("credit"), "nabu_show passage payload carries the credit"
      docp = payload(call("nabu_show", { "urn" => "urn:nabu:titus-avestan:avest001" }))
      assert_equal CREDIT, docp.fetch("credit"), "the document header carries it too"

      hit = payload(call("nabu_search", { "query" => "mazdaiiasnō" })).fetch("matches").first
      assert_equal CREDIT, hit.fetch("credit"), "nabu_search match payload carries it"
    end

    def test_uncredited_source_payloads_carry_no_credit_key
      seed_corpus
      shown = payload(call("nabu_show", { "urn" => "#{@grc.urn}:1.1" }))
      refute shown.key?("credit"), "an uncredited source must not emit a credit key"
      hit = payload(call("nabu_search", { "query" => "μηνιν" })).fetch("matches").first
      refute hit.key?("credit")
    end

    # -- P44-3 parity pins: term-less browse, meter, findspot, place, reuse, wired --

    # Term-less browse (the CLI's citation-prefix show): a shortened urn
    # between document and passage grain lists everything below it through
    # the RangeResult shape — boundary-exact, no search hit needed first.
    def test_show_citation_prefix_lists_the_children_boundary_exact
      doc = make_document(urn: "urn:nabu:titus-avestan:avest020", title: "Yasna", language: "ave")
      make_passage(doc, urn: "#{doc.urn}:Y.19.1.a", text: "frauuarāne", sequence: 0, language: "ave")
      make_passage(doc, urn: "#{doc.urn}:Y.19.1.b", text: "mazdaiiasnō", sequence: 1, language: "ave")
      make_passage(doc, urn: "#{doc.urn}:Y.19.10.a", text: "zaraθuštriš", sequence: 2, language: "ave")
      rebuild!

      body = payload(call("nabu_show", { "urn" => "#{doc.urn}:Y.19.1" }))
      assert_equal "range", body.fetch("type"), "a citation prefix serves the range shape"
      assert_equal ["#{doc.urn}:Y.19.1.a", "#{doc.urn}:Y.19.1.b"],
                   body.fetch("passages").map { |p| p.fetch("urn") },
                   "boundary-exact: Y.19.1 opens into .a/.b and never swallows Y.19.10"
      body.fetch("passages").each do |passage|
        assert_equal %w[ave open], [passage.fetch("language"), passage.fetch("license_class")],
                     "every listed child carries the contract fields"
      end
      assert_equal 3, body.fetch("total"), "total stays the document's full passage count"
    end

    # The meter enrichment (the CLI's P44-7 meter line): a scanned passage
    # carries the additive meter object; every unscanned payload stays
    # byte-identical (no key, never an empty one).
    def test_show_passage_carries_the_meter_enrichment_when_scanned
      seed_corpus
      passage_id = @catalog[:passages].where(urn: "#{@grc.urn}:1.1").get(:id)
      @catalog[:enrichments].insert(
        passage_id: passage_id, kind: "meter", model: "pedecerto",
        payload_json: JSON.generate({ "meter" => "H", "pattern" => "DSSS" }), at: Time.utc(2026, 7, 24)
      )

      scanned = payload(call("nabu_show", { "urn" => "#{@grc.urn}:1.1" }))
      assert_equal({ "meter" => "H", "pattern" => "DSSS", "producer" => "pedecerto" },
                   scanned.fetch("meter"), "the scansion rides the passage payload with provenance")

      plain = payload(call("nabu_show", { "urn" => "#{@grc.urn}:1.2" }))
      refute plain.key?("meter"), "an unscanned passage must not emit a meter key"
    end

    # P152: a silver (machine) scansion carries its grade; gold keeps the
    # three-key shape (above).
    def test_show_passage_names_a_silver_scansion_grade
      seed_corpus
      passage_id = @catalog[:passages].where(urn: "#{@grc.urn}:1.2").get(:id)
      @catalog[:enrichments].insert(
        passage_id: passage_id, kind: "meter", model: "nabu-scan",
        payload_json: JSON.generate({ "meter" => "dactylic hexameter", "pattern" => "-uu --", "grade" => "silver" }),
        at: Time.utc(2026, 11, 2)
      )

      meter = payload(call("nabu_show", { "urn" => "#{@grc.urn}:1.2" })).fetch("meter")
      assert_equal({ "meter" => "dactylic hexameter", "pattern" => "-uu --", "producer" => "nabu-scan",
                     "grade" => "silver" }, meter)
    end

    # P59-3: the resolved lect rides the passage envelope — merged only
    # when the document carries a materialized lect facet row ("no row
    # means identity"), so every bare-code payload stays byte-identical.
    def test_show_passage_carries_the_materialized_lect
      seed_corpus
      grc_id = @catalog[:documents].where(urn: @grc.urn).get(:id)
      @catalog[:document_facets].insert(document_id: grc_id, facet: "lect", value: "grc:koi")

      shown = payload(call("nabu_show", { "urn" => "#{@grc.urn}:1.1" }))
      assert_equal "grc:koi", shown.fetch("lect"),
                   "the materialized per-document resolution — journal rulings included"

      plain = payload(call("nabu_show", { "urn" => "#{@eng.urn}:1.1" }))
      refute plain.key?("lect"), "no facet row means identity — the key never appears bare"
    end

    def test_show_passage_provenance_stamps_are_utc_dates
      seed_corpus
      passage_id = @catalog[:passages].where(urn: "#{@grc.urn}:1.1").get(:id)
      @catalog[:provenance].insert(event: "enriched", passage_id: passage_id, tool: "t",
                                   at: Time.now)
      shown = payload(call("nabu_show", { "urn" => "#{@grc.urn}:1.1" }))
      stamps = shown.fetch("provenance").map { |event| event.fetch("at") }.reject(&:empty?)
      refute_empty stamps
      assert(stamps.all? { |at| at.match?(/\A\d{4}-\d{2}-\d{2}\z/) }, "a date, no hour, no zone: #{stamps}")
    end

    # P81 U-5: the facet row's provenance basis rides as lect_basis, and a
    # ruling that STATES a below-certain tier merges the lect_certainty
    # object — certain and untiered bases add no certainty key (the
    # empty-hash idiom), a basis-less legacy row adds neither key.
    def test_show_passage_glosses_the_lect_tier_from_the_facet_basis
      seed_corpus
      grc_id = @catalog[:documents].where(urn: @grc.urn).get(:id)
      @catalog[:document_facets].insert(document_id: grc_id, facet: "lect",
                                        value: "grc:koi", raw: "rule:sef")
      rules = Nabu::LectRules.new(rules: [
                                    Nabu::LectRules::Rule.new(id: "sef", sources: ["src"], code: "grc",
                                                              facet: "period", map: {},
                                                              tier: "approximation")
                                  ])

      shown = payload(tools(lect_rules: rules).call("nabu_show", { "urn" => "#{@grc.urn}:1.1" }))
      assert_equal "grc:koi", shown.fetch("lect")
      assert_equal "rule:sef", shown.fetch("lect_basis")
      assert_equal({ "tier" => "probable", "upstream" => "approximation", "carrier" => "lect-tier" },
                   shown.fetch("lect_certainty"))

      @catalog[:document_facets].where(document_id: grc_id, facet: "lect").update(raw: "owner")
      certain = payload(tools(lect_rules: rules).call("nabu_show", { "urn" => "#{@grc.urn}:1.1" }))
      assert_equal "owner", certain.fetch("lect_basis"), "provenance always rides"
      refute certain.key?("lect_certainty"), "an owner ruling is certain — no certainty object"

      @catalog[:document_facets].where(document_id: grc_id, facet: "lect").update(raw: nil)
      legacy = payload(tools(lect_rules: rules).call("nabu_show", { "urn" => "#{@grc.urn}:1.1" }))
      refute legacy.key?("lect_basis"), "a pre-P81 row carries no basis — no key, honestly"
      refute legacy.key?("lect_certainty")
    end

    def lilybaeum_resolver
      Nabu::Pleiades.from_entries([{
                                    "id" => "462281", "title" => "Lilybaeum",
                                    "reprPoint" => [12.43, 37.80], "placeTypes" => ["settlement"],
                                    "names" => [{ "attestations" => [{ "timePeriod" => "archaic" },
                                                                     { "timePeriod" => "roman" }] }]
                                  }])
    end

    def seed_epigraphy
      isicily = Nabu::Store::Source.create(
        slug: "isicily", name: "I.Sicily", adapter_class: "TestAdapter",
        license_class: "attribution", enabled: true
      )
      @stone = make_document(source: isicily, urn: "urn:nabu:isicily:ISic000001",
                             title: "Funerary inscription", language: "lat")
      @catalog[:documents].where(id: @stone.id)
                          .update(metadata_json: JSON.generate({ "place" => { "pleiades" => "462281" } }))
      make_passage(@stone, urn: "#{@stone.urn}:1", text: "dis manibus sacrum", sequence: 0, language: "lat")
      unlinked = make_document(source: isicily, urn: "urn:nabu:isicily:ISic000002",
                               title: "Fragment", language: "lat")
      @catalog[:documents].where(id: unlinked.id)
                          .update(metadata_json: JSON.generate({ "findspot" => "near Lilybaeum, west gate" }))
      make_passage(unlinked, urn: "#{unlinked.urn}:1", text: "hic iacet", sequence: 0, language: "lat")
      rebuild!
    end

    # The findspot line (the CLI's P44-2 show consumer): captured id + dump
    # present → the additive findspot object on passage AND document payloads.
    def test_show_findspot_rides_passage_and_document_payloads_when_the_dump_resolves
      seed_epigraphy
      rig = tools(pleiades: lilybaeum_resolver)

      shown = payload(rig.call("nabu_show", { "urn" => "#{@stone.urn}:1" }))
      # Contract bump 2026-10-22 (deliberate, docs/mcp.md): the findspot
      # block gains the gazetteer's attribution envelope, like the nabu_place
      # card — the served Pleiades facts carry their CC BY source line.
      findspot = shown.fetch("findspot")
      assert_equal %w[pleiades_id title place_types attribution], findspot.keys
      assert_equal({ "pleiades_id" => "462281", "title" => "Lilybaeum", "place_types" => ["settlement"] },
                   findspot.except("attribution"), "the passage payload carries the resolved findspot")
      attribution = findspot.fetch("attribution")
      assert_equal %w[source license_class license upstream_url uri], attribution.keys
      assert_equal %w[pleiades attribution https://pleiades.stoa.org/places/462281],
                   attribution.values_at("source", "license_class", "uri")
      assert_match(/CC BY 3\.0/, attribution.fetch("license"))

      docp = payload(rig.call("nabu_show", { "urn" => @stone.urn }))
      assert_equal "Lilybaeum", docp.fetch("findspot").fetch("title"), "the document header carries it too"
    end

    # The dump may be ABSENT on MCP hosts: no findspot key, byte-identical to
    # the pre-P44 payload (the CLI's exact degradation).
    def test_show_findspot_absent_without_the_dump
      seed_epigraphy
      shown = payload(call("nabu_show", { "urn" => "#{@stone.urn}:1" }))
      refute shown.key?("findspot"), "no dump → no findspot key, never a null one"
      docp = payload(call("nabu_show", { "urn" => @stone.urn }))
      refute docp.key?("findspot")
    end

    # -- the timeline block (P76 U-2 — the survey's biggest measured gap) -------

    def test_show_carries_the_timeline_block_with_certainty
      doc = make_document(urn: "urn:t:dated")
      make_passage(doc, urn: "urn:t:dated:1", text: "στρατηγος", sequence: 0)
      @catalog[:document_axes].insert(document_id: doc.id, not_before: -113, not_after: -113,
                                      precision: "low", place_name: "Alexandrou Nesos ?",
                                      axis_source: "hgv")
      rebuild!

      block = payload(call("nabu_show", { "urn" => "urn:t:dated:1" })).fetch("timeline")
      assert_equal(-113, block.fetch("not_before"))
      assert_equal "low", block.fetch("precision")
      assert_equal({ "tier" => "uncertain", "upstream" => "low", "carrier" => "hgv-precision" },
                   block.fetch("certainty"))
      assert_equal "probable", block.fetch("place_certainty").fetch("tier"),
                   "the cataloguer's trailing ? glosses structurally"
      docp = payload(call("nabu_show", { "urn" => "urn:t:dated" }))
      assert docp.key?("timeline"), "the document header carries the block too"
    end

    # A circa date from any source (middle-turkic's "Around 1362") carries
    # a neutral carrier, never the papyri's HGV precision.
    def test_show_tags_a_circa_date_with_a_neutral_carrier
      doc = make_document(urn: "urn:t:circa")
      make_passage(doc, urn: "urn:t:circa:1", text: "bitig", sequence: 0)
      @catalog[:document_axes].insert(document_id: doc.id, not_before: 1362, not_after: 1362,
                                      precision: "circa", axis_source: "middle-turkic")
      rebuild!

      block = payload(call("nabu_show", { "urn" => "urn:t:circa:1" })).fetch("timeline")
      assert_equal({ "tier" => "probable", "upstream" => "circa", "carrier" => "date-approximation" },
                   block.fetch("certainty"))
    end

    def test_show_timeline_absent_on_undated_documents_and_silent_at_certain
      doc = make_document(urn: "urn:t:undated")
      make_passage(doc, urn: "urn:t:undated:1", text: "στρατηγος", sequence: 0)
      dated = make_document(urn: "urn:t:plain")
      make_passage(dated, urn: "urn:t:plain:1", text: "στρατηγος", sequence: 0)
      @catalog[:document_axes].insert(document_id: dated.id, not_before: 100, not_after: 199,
                                      precision: "range", place_name: "Oxyrhynchus",
                                      axis_source: "hgv")
      rebuild!

      undated = payload(call("nabu_show", { "urn" => "urn:t:undated:1" }))
      refute undated.key?("timeline"), "undated → no key, byte-identical payload"
      block = payload(call("nabu_show", { "urn" => "urn:t:plain:1" })).fetch("timeline")
      refute block.key?("certainty"), "a width word merges no certainty object"
      refute block.key?("place_certainty"), "an unqueried place merges nothing"
    end

    # A role place (a letter's destination) carries its role in the record:
    # the place stays verbatim, the role and its words ride beside it; a
    # main row's block carries neither key.
    def test_show_timeline_names_the_role_of_a_role_place
      doc = make_document(urn: "urn:t:letter")
      make_passage(doc, urn: "urn:t:letter:1", text: "שלום", sequence: 0)
      @catalog[:document_axes].insert(document_id: doc.id, place_name: "Jerusalem",
                                      axis_source: "pgp-geniza-destination")
      rebuild!

      block = payload(call("nabu_show", { "urn" => "urn:t:letter:1" })).fetch("timeline")
      assert_equal %w[Jerusalem destination destination],
                   block.values_at("place", "place_role", "place_role_label")
      @catalog[:document_axes].update(axis_source: "pgp-geniza")
      main = payload(call("nabu_show", { "urn" => "urn:t:letter:1" })).fetch("timeline")
      refute main.key?("place_role"), "a main row's place is not a role place"
    end

    # -- nabu_place (P44-3: the place desk, added for CLI parity) ---------------

    def test_place_by_id_returns_the_card_holdings_and_unlinked_tail
      seed_epigraphy
      body = payload(tools(pleiades: lilybaeum_resolver).call("nabu_place", { "query" => "462281" }))
      assert_equal "place", body.fetch("type")
      assert body.fetch("dump_loaded")
      card = body.fetch("cards").fetch(0)
      assert_equal ["462281", "Lilybaeum", ["settlement"], %w[archaic roman]],
                   [card.fetch("pleiades_id"), card.fetch("title"),
                    card.fetch("place_types"), card.fetch("time_periods")]
      assert_equal [{ "source" => "isicily", "documents" => 1 }], card.fetch("holdings")
      assert_equal "Lilybaeum", body.fetch("unlinked_term")
      assert_equal [{ "source" => "isicily", "documents" => 1 }], body.fetch("unlinked"),
                   "the id-less findspot-text mention is a labelled tail, never merged"
      assert_match(/never merged/, body.fetch("note"))
    end

    # A source whose documents the place holds through a role place carries
    # the role beside its axis row; a plain axis row carries no roles key.
    def test_place_axis_rows_name_the_documents_held_in_another_role
      seed_epigraphy
      @catalog[:document_axes].insert(document_id: @stone.id, place_ref: "pleiades:462281",
                                      axis_source: "oracc-sender")
      card = payload(tools(pleiades: lilybaeum_resolver).call("nabu_place", { "query" => "462281" }))
             .fetch("cards").fetch(0)
      assert_equal [{ "source" => "isicily", "documents" => 1,
                      "roles" => [{ "role" => "sender", "label" => "the sender's place", "documents" => 1 }] }],
                   card.fetch("axis_holdings")
      @catalog[:document_axes].update(axis_source: "isicily")
      plain = payload(tools(pleiades: lilybaeum_resolver).call("nabu_place", { "query" => "462281" }))
              .fetch("cards").fetch(0)
      assert_equal [{ "source" => "isicily", "documents" => 1 }], plain.fetch("axis_holdings")
    end

    # The place card's documents by century — the earliest upstream date
    # of each document counted there, the undated ones apart — and the
    # command that prints the same card.
    def test_place_card_counts_its_documents_by_century
      seed_epigraphy
      @catalog[:document_axes].insert(document_id: @stone.id, not_before: 101, not_after: 250,
                                      precision: "range", axis_source: "isicily")
      body = payload(tools(pleiades: lilybaeum_resolver).call("nabu_place", { "query" => "462281" }))
      card = body.fetch("cards").fetch(0)

      assert_equal [{ "century" => 2, "label" => "2nd c. CE", "documents" => 1 }], card.fetch("centuries")
      assert_equal 0, card.fetch("undated")
      assert_equal "nabu place 462281", body.fetch("command")
    end

    # P75 C-3: crosswalk equivalences ride the card present-only — no
    # rows, no key (the empty-hash idiom; pre-P75 payloads byte-identical).
    def test_place_card_carries_crosswalk_equivalences_present_only
      seed_epigraphy
      rig = tools(pleiades: lilybaeum_resolver)
      card = payload(rig.call("nabu_place", { "query" => "462281" })).fetch("cards").fetch(0)
      refute card.key?("equivalences"), "no crosswalk rows → no key, never an empty one"

      @catalog[:place_crosswalk].insert(source: "t", gazetteer_a: "pleiades", id_a: "462281",
                                        gazetteer_b: "tm", id_b: "33")
      card = payload(rig.call("nabu_place", { "query" => "462281" })).fetch("cards").fetch(0)
      assert_equal ["tm:33"], card.fetch("equivalences")
    end

    # P81 U-3 (survey A3): a gazetteer's own "?"-suffixed title merges the
    # cataloguer's-"?" certainty object beside the verbatim title; unmarked
    # titles stay byte-identical (the empty-hash idiom).
    def test_place_card_glosses_a_query_suffixed_title
      seed_epigraphy
      doubtful = Nabu::Pleiades.from_entries([{
                                               "id" => "580101", "title" => "Limenas Chersonesou?",
                                               "reprPoint" => [25.02, 35.12],
                                               "placeTypes" => ["settlement"], "names" => []
                                             }])
      card = payload(tools(pleiades: doubtful).call("nabu_place", { "query" => "580101" }))
             .fetch("cards").fetch(0)
      assert_equal "Limenas Chersonesou?", card.fetch("title"), "the upstream mark rides verbatim"
      assert_equal({ "tier" => "probable", "upstream" => "?", "carrier" => "cataloguer-query" },
                   card.fetch("title_certainty"))

      plain = payload(tools(pleiades: lilybaeum_resolver).call("nabu_place", { "query" => "462281" }))
              .fetch("cards").fetch(0)
      refute plain.key?("title_certainty"), "an unmarked title adds no key"
    end

    # The reference-data envelope: gazetteer FACTS carry the gazetteer's
    # CC BY attribution (license verbatim from the adapter manifest + the
    # place's upstream URI); a fact-less card carries no attribution key.
    def test_place_card_with_gazetteer_facts_carries_the_pleiades_attribution
      seed_epigraphy
      card = payload(tools(pleiades: lilybaeum_resolver).call("nabu_place", { "query" => "462281" }))
             .fetch("cards").fetch(0)
      attribution = card.fetch("attribution")
      assert_equal "pleiades", attribution.fetch("source")
      assert_equal "attribution", attribution.fetch("license_class")
      assert_match(/CC BY 3\.0/, attribution.fetch("license"))
      assert_equal "https://pleiades.stoa.org/places/462281", attribution.fetch("uri")

      bare = payload(call("nabu_place", { "query" => "462281" })).fetch("cards").fetch(0)
      refute bare.key?("attribution"), "no gazetteer facts served → nothing to attribute"
    end

    def test_place_by_exact_title_and_unknown_title
      seed_epigraphy
      rig = tools(pleiades: lilybaeum_resolver)
      body = payload(rig.call("nabu_place", { "query" => "lilybaeum" }))
      assert_equal "462281", body.fetch("cards").fetch(0).fetch("pleiades_id"),
                   "exact title match is case-insensitive"

      miss = rig.call("nabu_place", { "query" => "Lilyb" })
      assert miss[:isError], "a prefix is not a title — exact only, a caller-fixable error"
      assert_match(/no place titled/, text_of(miss))
    end

    # Dump-absent degradation, exactly the CLI's: an id still counts holdings
    # (fact-less card, honest note); a NAME lookup is a graceful state note
    # with the sync hint, never a crash and never isError.
    def test_place_without_the_dump_degrades_like_the_cli
      seed_epigraphy
      body = payload(call("nabu_place", { "query" => "462281" }))
      refute body.fetch("dump_loaded")
      card = body.fetch("cards").fetch(0)
      assert_equal [{ "source" => "isicily", "documents" => 1 }], card.fetch("holdings"),
                   "the catalog side needs no dump"
      refute card.key?("title")
      assert_match(/dump not synced/, card.fetch("note"))

      name = call("nabu_place", { "query" => "Lilybaeum" })
      refute name[:isError], "a missing dump is a corpus state, not a caller error"
      assert_match(/sync pleiades/, text_of(name))
    end

    def test_place_needs_a_query
      assert_raises(Nabu::MCP::Tools::InvalidArguments) { call("nabu_place", {}) }
    end

    # -- nabu_signs (P53-2): the sign desk over Query::Signs -------------------

    SIGN_LIST = Nabu::SignList.load(File.join(Nabu::TestSupport.fixtures("osl"), "osl.asl"))

    def signs_tools(**)
      tools(sign_list: SIGN_LIST, **)
    end

    def test_signs_text_mode_serves_the_frozen_contract_records
      result = signs_tools.call("nabu_signs", { "text" => "szesz idₓ" })
      body = payload(result)
      assert_equal "text", body.fetch("mode")
      tokens = body.fetch("lines").first.fetch("tokens")
      assert_equal(
        { "input_value" => "šeš", "status" => "deterministic", "sign_name" => "ŠEŠ",
          "codepoints" => ["U+122C0"], "candidates" => [], "language_qualifier" => nil },
        tokens.first, "the CLI --json contract and the MCP payload are ONE contract"
      )
      assert_equal "ambiguous", tokens.last.fetch("status")
      assert_equal(["|A.BARA₂|", "|UD.ŠEŠ.KI|"],
                   tokens.last.fetch("candidates").map { |c| c.fetch("sign_name") })
    end

    def test_signs_urn_mode_reads_the_catalog_passage
      seed_signs_corpus
      result = signs_tools.call("nabu_signs", { "urn" => "urn:nabu:cdli:p1:o.1" })
      body = payload(result)
      assert_equal "urn", body.fetch("mode")
      assert_equal "sux", body.fetch("language")
      assert_equal "cdli", body.fetch("source")
      assert_equal(["šeš"],
                   body.fetch("lines").first.fetch("tokens").map { |t| t.fetch("input_value") })
    end

    # The reference envelope on the sign desk: the sign identities come from
    # the OSL (sign_list envelope, every mode); urn mode additionally
    # carries the TEXT's effective license_class beside its source.
    def test_signs_payload_carries_the_sign_list_envelope_and_the_text_license
      text_mode = payload(signs_tools.call("nabu_signs", { "text" => "szesz" }))
      assert_equal "osl", text_mode.dig("sign_list", "source")
      assert_equal "open", text_mode.dig("sign_list", "license_class")
      assert_match(/CC0/, text_mode.dig("sign_list", "license"))
      refute text_mode.key?("license_class"), "raw text has no catalog license to report"

      seed_signs_corpus
      urn_mode = payload(signs_tools.call("nabu_signs", { "urn" => "urn:nabu:cdli:p1:o.1" }))
      assert_equal %w[cdli attribution], [urn_mode.fetch("source"), urn_mode.fetch("license_class")]
      assert_equal "osl", urn_mode.dig("sign_list", "source")
    end

    # The signs themselves, as the command line prints them: each line
    # carries its tokens' glyphs in token order (an unresolved token
    # empty, an ambiguous one its candidates joined by "/"), so a reader
    # of the tool sees 𒋀 without converting U+122C0. The token records
    # stay the frozen contract.
    def test_signs_lines_carry_the_glyphs
      line = payload(signs_tools.call("nabu_signs", { "text" => "szesz idₓ x" })).fetch("lines").first
      assert_equal ["𒋀", "𒀀𒁈/𒌓𒋀𒆠", ""], line.fetch("glyphs")
      assert_equal(%w[input_value status sign_name codepoints candidates language_qualifier],
                   line.fetch("tokens").first.keys)
    end

    def test_signs_needs_exactly_one_of_urn_and_text
      assert_raises(Nabu::MCP::Tools::InvalidArguments) { signs_tools.call("nabu_signs", {}) }
      assert_raises(Nabu::MCP::Tools::InvalidArguments) do
        signs_tools.call("nabu_signs", { "urn" => "urn:x", "text" => "szesz" })
      end
    end

    def test_signs_rejects_an_unknown_dialect
      assert_raises(Nabu::MCP::Tools::InvalidArguments) do
        signs_tools.call("nabu_signs", { "text" => "aj", "dialect" => "klingon" })
      end
    end

    def test_signs_etcsl_dialect_folds_before_resolution
      result = signs_tools.call("nabu_signs", { "text" => "aj", "dialect" => "etcsl" })
      token = payload(result).fetch("lines").first.fetch("tokens").first
      assert_equal "aŋ", token.fetch("input_value")
      assert_equal "AK", token.fetch("sign_name")
    end

    def test_signs_without_the_sign_list_notes_the_sync_hint
      result = call("nabu_signs", { "text" => "szesz" })
      refute result[:isError]
      assert_match(/nabu sync osl/, text_of(result), "lane off is a corpus state, never an error")
    end

    # -- nabu_char (P68-3): the P65 --json contracts over MCP ----------------

    HIEROGLYPHS = Nabu::Hieroglyphs.load(
      File.join(Nabu::TestSupport.fixtures("unikemet"), "Unikemet.txt")
    )

    def char_tools(**)
      tools(sign_list: SIGN_LIST, hieroglyphs: HIEROGLYPHS, **)
    end

    def test_char_serves_the_cuneiform_sign_card_contract
      body = payload(char_tools.call("nabu_char", { "query" => "SZESZ" }))
      assert_equal "ŠEŠ", body.dig("card", "name")
      assert_equal ["U+122C0"], body.dig("card", "codepoints")
      assert_equal ["535"], body.dig("card", "lists", "MZL"),
                   "the CLI --json contract and the MCP payload are ONE contract"
    end

    def test_char_ambiguous_value_lists_all_candidates
      body = payload(char_tools.call("nabu_char", { "query" => "idₓ" }))
      assert_nil body["card"]
      assert_equal(["|A.BARA₂|", "|UD.ŠEŠ.KI|"], body["candidates"].map { |c| c["name"] })
    end

    def test_char_serves_the_hieroglyph_card_by_gardiner_code_and_glyph
      body = payload(char_tools.call("nabu_char", { "query" => "G5" }))
      assert_equal "U+13143", body.dig("card", "codepoint")
      glyph = payload(char_tools.call("nabu_char", { "query" => "𓅃" }))
      assert_equal "G-12-002", glyph.dig("card", "cat")
    end

    JSESH_SIGNS = Nabu::JseshSigns.load(
      File.join(Nabu::TestSupport.fixtures("jsesh-signs"), "signs_description.xml")
    )

    # The JSesh panel rides the hieroglyph card additively and its dataset
    # joins the attribution list; a JSesh-only code answers on the name lane.
    def test_char_hieroglyph_card_carries_the_jsesh_panel_and_its_attribution
      body = payload(char_tools(jsesh_signs: JSESH_SIGNS).call("nabu_char", { "query" => "G43" }))
      assert_equal "Z7", body.dig("card", "jsesh_sign", "variant_of", 0, "code")
      roles = body.fetch("attribution").to_h { |a| [a["source"], a["role"]] }
      assert_equal({ "unikemet" => "sign spine", "jsesh-signs" => "sign descriptions" }, roles)
      only = payload(char_tools(jsesh_signs: JSESH_SIGNS).call("nabu_char", { "query" => "A1A" }))
      assert_nil only.dig("card", "codepoint")
      assert_equal "A1A", only.dig("card", "jsesh")
      extended = payload(char_tools(jsesh_signs: JSESH_SIGNS).call("nabu_char", { "query" => "US1Z100EXT" }))
      assert_equal "US1Z100EXT", extended.dig("card", "jsesh_sign", "code")
      missing = payload(char_tools(jsesh_signs: JSESH_SIGNS).call("nabu_char", { "query" => "US1Z999EXT" }))
      assert_nil missing["card"]
      plain = payload(char_tools.call("nabu_char", { "query" => "G43" }))
      assert_nil plain.dig("card", "jsesh_sign")
      assert_equal(%w[unikemet], plain.fetch("attribution").map { |a| a["source"] })
    end

    # The reference envelope on the sign card: the answering spine's
    # source/license_class/license ride top-level beside the frozen
    # contract keys; attribution lists every contributing dataset.
    def test_char_payloads_carry_the_answering_spine_license
      cuneiform = payload(char_tools.call("nabu_char", { "query" => "SZESZ" }))
      assert_equal %w[osl open], [cuneiform.fetch("source"), cuneiform.fetch("license_class")]
      assert_match(/CC0/, cuneiform.fetch("license"))
      assert_equal(["osl"], cuneiform.fetch("attribution").map { |row| row.fetch("source") })
      assert_equal "ŠEŠ", cuneiform.dig("card", "name"), "the frozen contract is untouched"

      hiero = payload(char_tools.call("nabu_char", { "query" => "G5" }))
      assert_equal %w[unikemet open], [hiero.fetch("source"), hiero.fetch("license_class")]
      assert_match(/UNICODE LICENSE/, hiero.fetch("license"))

      empty = payload(char_tools.call("nabu_char", { "query" => "NOSUCH" }))
      assert_equal "osl", empty.fetch("source"), "the lane that answered (honestly empty) is named"
    end

    def test_char_card_attributes_the_wiktionary_senses_shelf
      wiktionary = Nabu::Store::Source.create(
        slug: "wiktionary-sux", name: "Wiktionary Sumerian", adapter_class: "TestAdapter",
        license: "CC-BY-SA + GFDL", license_class: "attribution", enabled: true
      )
      shelf = @catalog[:dictionaries].insert(source_id: wiktionary.id, slug: "wiktionary-sux",
                                             title: "Wiktionary (Sumerian)", language: "sux")
      @catalog[:dictionary_entries].insert(
        dictionary_id: shelf, urn: "urn:nabu:dict:wiktionary-sux:x", entry_id: "𒋀:noun:1",
        key_raw: "𒋀", headword: "𒋀", headword_folded: "𒋀", gloss: "brother", body: "brother",
        content_sha256: "x"
      )
      body = payload(char_tools.call("nabu_char", { "query" => "SZESZ" }))
      refute_empty body.dig("card", "senses"), "the rig joins a sense"
      wikt = body.fetch("attribution").find { |row| row.fetch("source") == "wiktionary-sux" }
      assert_equal ["attribution", "CC-BY-SA + GFDL"], [wikt.fetch("license_class"), wikt.fetch("license")]
    end

    def test_char_han_input_without_the_han_dictionaries_says_how_to_add_them
      result = char_tools.call("nabu_char", { "query" => "棄" })
      refute result[:isError]
      assert_match(/nabu sync unihan/, text_of(result))
    end

    def test_char_without_any_sign_module_notes_the_sync_hint
      result = call("nabu_char", { "query" => "SAR" })
      refute result[:isError]
      assert_match(/nabu sync osl/, text_of(result))
    end

    def test_char_unknown_name_answers_the_honest_empty_contract
      body = payload(char_tools.call("nabu_char", { "query" => "NOSUCH" }))
      assert_nil body["card"]
      assert_empty body["candidates"]
    end

    def test_signs_unknown_urn_is_informative_not_an_error
      result = signs_tools.call("nabu_signs", { "urn" => "urn:nabu:cdli:p999" })
      refute result[:isError]
      assert_match(/urn not found/, text_of(result))
    end

    def test_signs_withholds_a_restricted_passage_by_default
      seed_signs_corpus
      result = signs_tools.call("nabu_signs", { "urn" => "urn:nabu:adhoc:atf:1" })
      assert_match(/research_private/, text_of(result), "names the class honestly")
      assert_match(/excludes by default/, text_of(result))
      refute_match(/šeš/, text_of(result), "the withheld text's readings never leak")

      opted = signs_tools.call("nabu_signs", { "urn" => "urn:nabu:adhoc:atf:1",
                                               "include_restricted" => true })
      assert_equal "urn", payload(opted).fetch("mode")
    end

    def test_signs_bounds_the_lines_with_an_honest_note
      result = signs_tools.call("nabu_signs", { "text" => "szesz\nmin\nuri5", "max_lines" => 2 })
      body = payload(result)
      assert_equal 2, body.fetch("lines").size
      assert_match(/3 line\(s\) total, showing 2/, body.fetch("note"))
    end

    def seed_signs_corpus
      cdli = Nabu::Store::Source.create(
        slug: "cdli", name: "CDLI", adapter_class: "TestAdapter", license_class: "attribution",
        enabled: true
      )
      doc = make_document(source: cdli, urn: "urn:nabu:cdli:p1", title: "Tablet", language: "sux")
      make_passage(doc, urn: "urn:nabu:cdli:p1:o.1", text: "szesz", sequence: 0, language: "sux")
      secret = make_document(source: @private, urn: "urn:nabu:adhoc:atf", title: "Private ATF",
                             language: "sux")
      make_passage(secret, urn: "urn:nabu:adhoc:atf:1", text: "szesz", sequence: 0, language: "sux")
    end

    # The "reuse" links kind (KITAB, upstream-computed alignments): the
    # kind vocabulary is open — nabu_links serves reuse edges with their
    # verbatim offset detail through the same grouped shape.
    def test_links_serves_the_reuse_kind_with_its_offset_detail
      seed_parallels
      journal = seed_links_journal
      run_id = Nabu::Store::LinksJournal.record_run!(
        journal, producer: "kitab-text-reuse", scope: "all", params: { kind: "reuse" },
                 code_version: "kitab-text-reuse/1"
      )
      Nabu::Store::LinksJournal.write_edge!(
        journal, from_urn: "urn:d:od:1.1", to_urn: "urn:d:pol:1", kind: "reuse",
                 score: nil, detail: "ms001→ms002 · b12-e40 · w3-w9", run_id: run_id
      )
      body = payload(tools(links: journal).call("nabu_links", { "urn" => "urn:d:od:1.1" }))
      edge = body.dig("kinds", "reuse").fetch(0)
      assert_equal "ms001→ms002 · b12-e40 · w3-w9", edge.fetch("detail"),
                   "the milestone/offset evidence rides verbatim"
      assert_equal "Histories", edge.fetch("document"), "the counterpart resolves like every kind"
    ensure
      journal&.disconnect
    end

    # P44-r4 byte-pin: the registry field rename (enabled: → wired:) must not
    # change one MCP payload byte — the frozen key stays `enabled`, mirroring
    # wired, and no `wired` key ever appears.
    def test_status_wired_rename_kept_the_enabled_payload_key
      seed_corpus
      registry = Nabu::SourceRegistry.new([
                                            Nabu::SourceRegistry::Entry.new(
                                              slug: "perseus", adapter_class_name: "TestAdapter",
                                              wired: false, sync_policy: "manual"
                                            )
                                          ])
      result = tools(registry: registry).call("nabu_status", {})
      body = payload(result)
      perseus = body.fetch("sources").find { |s| s.fetch("slug") == "perseus" }
      assert_equal false, perseus.fetch("enabled"), "the frozen `enabled` key mirrors registry wired"
      refute_match(/"wired"/, text_of(result), "the rename must never surface a new payload key")
    end

    # The withholding rule: a note on a research_private/restricted document
    # follows the DOCUMENT's withholding — the withheld response carries no
    # notes, so a note can never leak a withheld text's content frame.
    def test_notes_on_a_withheld_document_are_withheld_with_it
      seed_corpus
      seed_note(urn: "urn:nabu:adhoc:notes:1", note: "The μυστικον passage frames the private survey.")

      withheld = call("nabu_show", { "urn" => "urn:nabu:adhoc:notes:1" })
      refute_match(/μυστικον/, text_of(withheld))
      refute_match(/private survey/, text_of(withheld), "the note is withheld with its target")

      opted = payload(call("nabu_show", { "urn" => "urn:nabu:adhoc:notes:1",
                                          "include_restricted" => true }))
      assert_match(/private survey/, opted.fetch("notes").first.fetch("note"),
                   "the deliberate opt-in serves the note beside its target")
    end

    def test_define_serves_entry_notes_by_default
      seed_shelf
      bare = payload(call("nabu_define", { "lemma" => "λόγος" })).fetch("entries").first
      refute bare.key?("notes"), "zero-signal silence before any note exists"
      entry_urn = bare.fetch("urn")
      seed_note(urn: entry_urn, note: "Anchor for the John 1.1 comparison.")

      entry = payload(call("nabu_define", { "lemma" => "λόγος" })).fetch("entries").first
      assert_equal(["Anchor for the John 1.1 comparison."], entry.fetch("notes").map { |n| n.fetch("note") })

      shown = payload(call("nabu_show", { "urn" => entry_urn }))
      assert_equal ["Anchor for the John 1.1 comparison."], shown.fetch("notes").map { |n| n.fetch("note") },
                   "show on the minted dict urn carries the same lane"
    end

    def test_status_excludes_restricted_material_from_coverage_counts
      seed_corpus
      body = payload(call("nabu_status"))
      assert_equal 4, body.fetch("totals").fetch("passages"),
                   "the research_private passage is not in the default coverage"
      assert_equal({ "research_private" => 1 }, body.fetch("excluded_by_default"))
      refute_match(/μυστικον/, JSON.generate(body))
    end

    # -- nabu_show: passage / document / range / parallel ------------------------

    def test_show_passage_carries_full_attribution
      seed_corpus
      body = payload(call("nabu_show", { "urn" => "#{@grc.urn}:1.1" }))
      assert_equal "passage", body.fetch("type")
      assert_equal "μῆνιν ἄειδε θεά", body.fetch("text")
      assert_equal "grc", body.fetch("language")
      assert_equal "open", body.fetch("license_class")
      assert_equal "perseus", body.fetch("source")
      assert_equal @grc.urn, body.fetch("document_urn")
    end

    # P27-0 pin: the display layer (config/display.yml, --display modes) is a
    # CLI-render concern only. MCP text is ALWAYS pristine — an hbo passage
    # comes back byte-identical, cantillation and all, no isolates — whatever
    # the repo's display config says.
    def test_show_serves_pristine_bytes_untouched_by_display_policy
      verse = "בְּרֵאשִׁ֖ית בָּרָ֣א אֱלֹהִ֑ים אֵ֥ת הַשָּׁמַ֖יִם וְאֵ֥ת הָאָֽרֶץ׃"
      hbo = make_document(urn: "urn:nabu:oshb:gen", title: "Genesis", language: "hbo")
      make_passage(hbo, urn: "#{hbo.urn}:1.1", text: verse, sequence: 0, language: "hbo")
      rebuild!
      assert File.exist?(File.join(Nabu::Config::PROJECT_ROOT, "config", "display.yml")),
             "the pin is only honest while a display policy is actually shipped"
      body = payload(call("nabu_show", { "urn" => "#{hbo.urn}:1.1" }))
      assert_equal verse, body.fetch("text"), "MCP text must be the stored bytes, never display-stripped"
      refute_includes body.fetch("text"), "⁧", "no RTL isolates on the MCP surface"
    end

    def test_show_document_lists_passages_each_with_license_fields
      seed_corpus
      body = payload(call("nabu_show", { "urn" => @grc.urn }))
      assert_equal "document", body.fetch("type")
      assert_equal 3, body.fetch("passages").size
      body.fetch("passages").each do |line|
        assert_equal "grc", line.fetch("language")
        assert_equal "open", line.fetch("license_class")
        assert line.fetch("urn").start_with?(@grc.urn)
      end
    end

    # -- nabu_show: the kind field (P100-5, the P44-3 additive-key idiom) ------

    def test_show_document_carries_its_kind_facet_rows
      seed_corpus
      @catalog[:document_facets].insert(document_id: @grc.id, facet: "kind",
                                        value: "narrative/epic", raw: "epic poetry")
      @catalog[:document_facets].insert(document_id: @grc.id, facet: "kind", value: "hymn")
      body = payload(call("nabu_show", { "urn" => @grc.urn }))
      assert_equal [{ "value" => "narrative/epic", "raw" => "epic poetry" },
                    { "value" => "hymn" }],
                   body.fetch("kind"),
                   "multi-label kind rows ride as {value, raw}, raw absent when upstream gave none"
    end

    def test_show_document_without_kind_facets_has_no_kind_key
      seed_corpus
      # A non-kind facet must not surface through the kind key either.
      @catalog[:document_facets].insert(document_id: @grc.id, facet: "genre", value: "epitaph")
      body = payload(call("nabu_show", { "urn" => @grc.urn }))
      refute body.key?("kind"), "an unclassified document's payload is byte-identical (additive key)"
    end

    def test_show_document_truncates_with_an_honest_note
      doc = make_document(urn: "urn:d:long")
      10.times { |i| make_passage(doc, urn: "urn:d:long:#{i}", text: "line #{i}", sequence: i) }
      rebuild!

      body = payload(call("nabu_show", { "urn" => "urn:d:long", "max_passages" => 4 }))
      assert_equal 4, body.fetch("passages").size
      assert_match(/showing 4 of 10/i, body.fetch("note"))
      assert_match(/range/i, body.fetch("note"), "the note teaches the range-urn escape hatch")
    end

    def test_show_range_slices_inclusively_and_reports_the_bounds
      seed_corpus
      body = payload(call("nabu_show", { "urn" => "#{@grc.urn}:1.1-1.2" }))
      assert_equal "range", body.fetch("type")
      assert_equal 2, body.fetch("passages").size
      assert_equal 3, body.fetch("total")
      assert_equal "#{@grc.urn}:1.1", body.fetch("start_urn")
    end

    def test_show_bad_range_endpoint_is_a_tool_error_not_a_crash
      seed_corpus
      result = call("nabu_show", { "urn" => "#{@grc.urn}:1.1-9.9" })
      assert result[:isError]
      assert_match(/range end not found/i, text_of(result))
    end

    def test_show_unknown_urn_is_informative_not_an_error
      seed_corpus
      result = call("nabu_show", { "urn" => "urn:d:nope" })
      refute result[:isError]
      assert_match(/not found/i, text_of(result))
      assert_match(/a search finds passages.*status shows what it holds/, text_of(result),
                   "points at the discovery tools")
      refute_match(/nabu_\w+/, text_of(result), "a page prints this note: no tool names")
    end

    # Error messages name the normalizer so an agent self-corrects in one
    # round trip — by its title (the tool's own "Reference normalizer"),
    # since a page prints the same note to a reader.
    def test_show_and_search_misses_name_the_reference_normalizer
      seed_corpus
      texts = [text_of(call("nabu_show", { "urn" => "urn:d:nope" })),
               payload(call("nabu_search", { "query" => "nonexistentword" })).fetch("note"),
               text_of(call("nabu_parallels", { "urn" => "urn:d:nope:1" }))]
      texts.each do |text|
        assert_match(/the reference normalizer turns a partial or misspelled title/, text)
        refute_match(/nabu_clarify/, text)
      end
      assert_equal "Reference normalizer", tools.definitions.find { |d| d[:name] == "nabu_clarify" }[:title]
    end

    # -- nabu_clarify: the reference normalizer ---------------------------------

    def test_clarify_resolves_a_passage_urn_with_its_citation_structure
      seed_corpus
      body = payload(call("nabu_clarify", { "query" => "#{@grc.urn}:1.2" }))
      assert_equal ["clarify", true, "#{@grc.urn}:1.2"], body.values_at("type", "is_ref", "resolved_urn")
      assert_equal %w[passage open perseus], body.fetch("ref").values_at("kind", "license_class", "source")
      structure = body.fetch("structure")
      assert_equal [3, "1.1", "1.3", 2, "1.2"],
                   structure.values_at("passages", "first_citation", "last_citation", "depth", "citation")
      assert_equal "#{@grc.urn}:1.1-1.2", structure.fetch("range_example")
    end

    def test_clarify_completes_a_misspelled_title_to_typed_candidates
      seed_corpus
      body = payload(call("nabu_clarify", { "query" => "Illiad" }))
      refute body.fetch("is_ref"), "a misspelling is never a resolution"
      assert_nil body.fetch("resolved_urn")
      row = body.fetch("completions").find { |c| c.fetch("key") == @grc.urn }
      assert_equal %w[title key type is_primary match source language license_class], row.keys,
                   "the recorded candidate shape"
      assert_equal ["Iliad", "document", true, "fuzzy"], row.values_at("title", "type", "is_primary", "match")
      assert body.dig("index", "present")
    end

    def test_clarify_reads_a_misspelled_title_plus_citation_as_a_near_title_candidate
      seed_corpus
      body = payload(call("nabu_clarify", { "query" => "Illiad 1.1" }))
      refute body.fetch("is_ref"), "a fuzzy title is never a resolution"
      first = body.fetch("completions").first
      assert_equal [@grc.urn, "#{@grc.urn}:1.1", "fuzzy"], first.values_at("key", "ref_urn", "match")
      assert_match(/near-title/, body.fetch("note"))
    end

    def test_clarify_lists_shared_titles_never_a_silent_pick
      seed_corpus
      second = make_document(urn: "urn:cts:greekLit:tlg0012.tlg001.first1k", title: "Iliad")
      make_passage(second, urn: "#{second.urn}:1.1", text: "μῆνιν", sequence: 0)
      rebuild!
      body = payload(call("nabu_clarify", { "query" => "iliad 1.1" }))
      assert body.fetch("is_ref")
      assert_nil body.fetch("resolved_urn"), "two editions titled Iliad both hold 1.1"
      assert_equal ["#{second.urn}:1.1", "#{@grc.urn}:1.1"].sort,
                   body.fetch("completions").map { |c| c.fetch("ref_urn") }.sort
      assert_match(/never a silent guess/, body.fetch("note"))
    end

    def test_clarify_withholds_restricted_titles_by_default
      seed_corpus
      keys = payload(call("nabu_clarify", { "query" => "private" })).fetch("completions").map { |c| c["key"] }
      refute_includes keys, "urn:nabu:adhoc:notes"
      opened = payload(call("nabu_clarify", { "query" => "private", "include_restricted" => true }))
      assert_includes opened.fetch("completions").map { |c| c["key"] }, "urn:nabu:adhoc:notes"
    end

    def test_clarify_without_the_lane_hints_honestly_and_needs_a_query
      seed_corpus
      Nabu::Store::Indexer.drop_clarify!(@fulltext)
      body = payload(call("nabu_clarify", { "query" => "Iliad" }))
      refute body.dig("index", "present")
      assert_empty body.fetch("completions")
      assert_match(/rake index:clarify/, body.fetch("note"))
      assert_raises(Nabu::MCP::Tools::InvalidArguments) { call("nabu_clarify", {}) }
    end

    def test_show_parallel_aligns_the_sibling_edition
      seed_corpus
      body = payload(call("nabu_show", { "urn" => "#{@grc.urn}:1.1", "parallel" => true }))
      assert_equal "parallel", body.fetch("type")
      assert_equal @eng.urn, body.fetch("right").fetch("urn")
      row = body.fetch("rows").fetch(0)
      assert_equal "Sing, goddess, the wrath", row.fetch("right").fetch("text")
      %w[left right].each do |side|
        line = row.fetch(side)
        assert line.key?("urn") && line.key?("language") && line.key?("license_class"),
               "every aligned passage carries urn/language/license_class"
      end
    end

    # P8-1b: the seed eng edition is ONE card (:1.1) owning three grc lines —
    # a coarse block. Its row carries the coverage fields so a model knows the
    # single translation block owns the whole grc span, not just line 1.1.
    def test_show_parallel_coarse_block_carries_coverage_fields
      seed_corpus
      body = payload(call("nabu_show", { "urn" => @grc.urn, "parallel" => true }))
      assert_equal "parallel", body.fetch("type")
      row = body.fetch("rows").fetch(0)
      assert_equal ":1.1", row.fetch("anchor")
      assert_equal ":1.1", row.fetch("covers_first")
      assert_equal ":1.3", row.fetch("covers_last")
      assert_equal false, row.fetch("clipped")
      assert_equal "Sing, goddess, the wrath", row.fetch("right").fetch("text")
      %w[urn language license_class].each { |k| assert row.fetch("left").key?(k) }
    end

    # The page asks for parallel: true and names no language: a work with no
    # English shows the first other language it is held in, and the record
    # names the rest (additive key).
    def test_show_parallel_with_no_language_named_falls_back_and_names_the_rest
      seed_corpus
      base = "urn:nabu:polyglotta-tlb:v1175"
      { "san3" => ["san-Latn", "rūpaṃ śūnyatā"], "lzh2" => %w[lzh 色即是空], "xct2" => %w[xct-Latn gzugs] }
        .each do |tail, (language, text)|
          document = make_document(urn: "#{base}-#{tail}", language: language)
          make_passage(document, urn: "#{base}-#{tail}:8", text: text, sequence: 0, language: language)
        end
      body = payload(call("nabu_show", { "urn" => "#{base}-lzh2:8", "parallel" => true }))
      assert_equal "parallel", body.fetch("type")
      assert_equal "san-Latn", body.fetch("right").fetch("language")
      assert_equal ["xct-Latn"], body.fetch("other_languages")

      named = text_of(call("nabu_show", { "urn" => "#{base}-lzh2:8", "parallel" => true, "parallel_lang" => "eng" }))
      assert_match(/held in san-Latn, xct-Latn/, named,
                   "the languages held are named (by name where the registry holds one)")
    end

    def test_show_parallel_range_clip_reports_the_shown_subrange
      seed_corpus
      body = payload(call("nabu_show", { "urn" => "#{@grc.urn}:1.2-1.3", "parallel" => true }))
      row = body.fetch("rows").fetch(0)
      assert row.fetch("clipped"), "the block extends past the sliced range"
      assert_equal ":1.1", row.fetch("covers_first")
      assert_equal ":1.3", row.fetch("covers_last")
      assert_equal ":1.2", row.fetch("shown_first")
      assert_equal ":1.3", row.fetch("shown_last")
    end

    def test_show_requires_a_urn
      assert_raises(Nabu::MCP::Tools::InvalidArguments) { call("nabu_show", {}) }
    end

    # -- nabu_show segmented (P54-2) -------------------------------------------
    # The additive contract: `segmented: true` on a Tibetan row adds a
    # present-only "segmented" key (the same space-joined rendering the CLI's
    # --segmented prints — Query::Show#segmented_text, ONE serializer); a
    # not-applicable call adds a present-only top-level "segmentation_note"
    # mirroring the CLI note. Flag off = byte-identical payloads.

    BUSTON_OPENING = "བདེ་བར་གཤེགས་པའི་"
    BUSTON_SEGMENTED = "བདེ་བ ར་ གཤེགས་པ འི་"

    def seed_tibetan_corpus
      @xct = make_document(urn: "urn:x:bu", title: "Buston", language: "xct")
      make_passage(@xct, urn: "urn:x:bu:1", text: BUSTON_OPENING, sequence: 0, language: "xct")
    end

    def tibetan_words
      Nabu::TibetanWords.load(Nabu::TestSupport.fixtures("nabu-data"))
    end

    def test_show_segmented_passage_gains_the_present_only_segmented_key
      seed_tibetan_corpus
      result = tools(tibetan_words: tibetan_words).call(
        "nabu_show", { "urn" => "urn:x:bu:1", "segmented" => true }
      )
      body = payload(result)
      assert_equal BUSTON_SEGMENTED, body.fetch("segmented")
      assert_equal BUSTON_OPENING, body.fetch("text"), "text stays the pristine stored bytes"
      refute body.key?("segmentation_note"), "an applicable call carries no note"
    end

    def test_show_segmented_document_grain_segments_each_passage_record
      seed_tibetan_corpus
      body = payload(tools(tibetan_words: tibetan_words).call(
                       "nabu_show", { "urn" => "urn:x:bu", "segmented" => true }
                     ))
      line = body.fetch("passages").fetch(0)
      assert_equal BUSTON_SEGMENTED, line.fetch("segmented")
      assert_equal BUSTON_OPENING, line.fetch("text")
    end

    def test_show_without_the_flag_is_byte_identical_no_segmented_keys
      seed_tibetan_corpus
      body = payload(tools(tibetan_words: tibetan_words).call("nabu_show", { "urn" => "urn:x:bu:1" }))
      refute body.key?("segmented")
      refute body.key?("segmentation_note")
      doc = payload(tools(tibetan_words: tibetan_words).call("nabu_show", { "urn" => "urn:x:bu" }))
      refute doc.key?("segmentation_note")
      doc.fetch("passages").each { |line| refute line.key?("segmented") }
    end

    def test_show_segmented_off_language_row_carries_the_note_instead
      seed_corpus
      body = payload(tools(tibetan_words: tibetan_words).call(
                       "nabu_show", { "urn" => "#{@grc.urn}:1.1", "segmented" => true }
                     ))
      assert_equal "segmentation: only for Tibetan-language texts (this row: grc)",
                   body.fetch("segmentation_note")
      refute body.key?("segmented")
      assert_equal "μῆνιν ἄειδε θεά", body.fetch("text"), "the plain payload still serves"
    end

    def test_show_segmented_without_the_seam_notes_the_sync_hint
      seed_tibetan_corpus
      body = payload(call("nabu_show", { "urn" => "urn:x:bu:1", "segmented" => true }))
      assert_equal "segmentation: nabu-data module not synced — run: nabu sync nabu-data",
                   body.fetch("segmentation_note")
      refute body.key?("segmented")
    end

    # -- nabu_status --------------------------------------------------------------

    def test_status_reports_sources_languages_and_recency
      seed_corpus
      body = payload(call("nabu_status"))
      perseus = body.fetch("sources").find { |s| s.fetch("slug") == "perseus" }
      assert_equal 2, perseus.fetch("documents")
      assert_equal 4, perseus.fetch("passages")
      assert_match(/2026-07-01/, perseus.fetch("last_sync_at").to_s)
      # One language, one code: the stored eng folds under the registry's
      # en, and languages_stored names the code the row sums.
      assert_equal({ "grc" => 3, "en" => 1 }, body.fetch("languages"))
      assert_equal({ "en" => ["eng"] }, body.fetch("languages_stored"))
      assert_equal({ "open" => 4 }, body.fetch("license_classes"))
    end

    # One source's row alone (`nabu status SOURCE`): the holdings page asks
    # it without the whole census; an unknown slug is refused by name.
    def test_status_of_one_source_answers_its_row_alone
      seed_corpus
      body = payload(call("nabu_status", { "source" => "perseus" }))

      assert_equal(["perseus"], body.fetch("sources").map { |s| s.fetch("slug") })
      assert_equal 2, body.fetch("sources").first.fetch("documents")
      refute body.key?("languages"), "the census is not computed for one source"
      error = assert_raises(Nabu::MCP::Tools::InvalidArguments) { call("nabu_status", { "source" => "persues" }) }

      assert_match(/perseus/, error.message)
    end

    # P42-7: the per-source holdings read the source_stats derived table (a
    # write-time aggregate) when present, sinking the O(corpus) live passage
    # aggregation this casually-callable surface otherwise ran per call. The
    # MCP response is a FROZEN CONTRACT, so the swap must be value-identical:
    # with the table present (seed_corpus derives it) and after dropping it
    # (a catalog predating migration 019), the WHOLE status payload — holdings
    # included — must come back byte-identical.
    def test_status_holdings_read_source_stats_and_fall_back_identically
      seed_corpus
      with_stats = payload(call("nabu_status"))
      # Sanity: the stats-fed holdings are the true live counts, not zeros.
      perseus = with_stats.fetch("sources").find { |s| s.fetch("slug") == "perseus" }
      assert_equal 2, perseus.fetch("documents")
      assert_equal 4, perseus.fetch("passages")

      @catalog.drop_table(:source_stats_languages)
      @catalog.drop_table(:source_stats)
      refute Nabu::Store::SourceStats.available?(@catalog), "the derived table is gone (pre-019 catalog)"

      without_stats = payload(call("nabu_status"))
      assert_equal with_stats, without_stats,
                   "the pre-019 live-aggregate fallback must be byte-identical to the stats read"
    end

    # P42-r2: the corpus-wide census fields (totals, languages,
    # license_classes, excluded_by_default) are COMPOSED from source_stats
    # plus ONE correction query bounded by license-overridden documents — the
    # live GROUP BYs over the full passages join (measured ~70s each at 62.8M
    # rows) run only on a pre-019 catalog. The MCP response is a frozen
    # contract, so the composition must be value-identical to the live
    # aggregation on an adversarial corpus: overrides in BOTH directions (a
    # visible-class source holding a doc overridden to an excluded class, an
    # excluded-class source holding a doc overridden to a visible class),
    # withdrawn docs, withdrawn passages inside live docs — including inside
    # an OVERRIDDEN doc, pinning the correction query to the same two-level
    # withdrawn rule the stats derivation applies — NULL-language passages on
    # both sides of the visibility line, and dictionary entries.
    def test_status_census_from_stats_matches_the_live_aggregation_exactly
      seed_census_corpus
      seed_shelf
      Nabu::Store::SourceStats.derive!(@catalog, note: "test")

      from_stats = payload(call("nabu_status"))

      @catalog.drop_table(:source_stats_languages)
      @catalog.drop_table(:source_stats)
      from_live = payload(call("nabu_status"))

      %w[totals languages license_classes excluded_by_default].each do |field|
        assert_equal from_live.fetch(field), from_stats.fetch(field),
                     "#{field} composed from stats must equal the live aggregation"
      end
      # Belt and braces against both paths agreeing on a wrong number: the
      # hand-computed truth for this corpus (worked out doc by doc in
      # #seed_census_corpus).
      assert_equal({ "open" => 5, "odbl" => 2 }, from_stats.fetch("license_classes"))
      assert_equal({ "restricted" => 2, "research_private" => 2 }, from_stats.fetch("excluded_by_default"))
      # The visible NULL-language passage rides as the "" key (a nil hash key
      # serialized by JSON.generate) — the excluded source's NULL passage must
      # NOT leak into it.
      assert_equal({ "grc" => 3, "en" => 1, "lat" => 1, "non" => 1, "" => 1 }, from_stats.fetch("languages"))
      assert_equal 3, from_stats.fetch("totals").fetch("documents")
      assert_equal 7, from_stats.fetch("totals").fetch("passages")
      assert_operator from_stats.fetch("totals").fetch("dictionary_entries"), :>, 0,
                      "dictionary entries must still ride the totals"
    end

    # Migration 065: the override correction reads the per-(override class,
    # language) passage counts stored on the stats rows instead of walking
    # the overridden documents' passages per call (1.29M overridden
    # documents on the live library made that walk ~44 s). Every census
    # field must equal the live-correction path, a NULL-language passage of
    # an overridden document included; and a row still NULL (not derived
    # yet) keeps the live correction for its source only.
    def test_status_census_reads_stored_override_passages
      seed_census_corpus
      seed_shelf
      nameless = make_document(source: @runic, urn: "urn:c:runic:freed", language: "non",
                               license_override: "restricted")
      make_passage(nameless, urn: "#{nameless.urn}:1", text: "nafn", sequence: 0, language: nil)
      Nabu::Store::SourceStats.derive!(@catalog, note: "test")
      stored = payload(call("nabu_status"))

      @catalog[:source_stats].update(license_override_passages_json: nil)
      live = payload(call("nabu_status"))
      Nabu::Store::SourceStats.fill_override_passages!(@catalog)
      @catalog[:source_stats].where(source_id: @runic.id).update(license_override_passages_json: nil)
      mixed = payload(call("nabu_status"))
      @catalog.alter_table(:source_stats) { drop_column :license_override_passages_json }
      pre065 = payload(call("nabu_status"))

      %w[totals languages license_classes excluded_by_default].each do |field|
        assert_equal live.fetch(field), stored.fetch(field), "#{field}: stored counts vs live correction"
        assert_equal live.fetch(field), mixed.fetch(field), "#{field}: one source still underived"
        assert_equal live.fetch(field), pre065.fetch(field), "#{field}: a catalog predating 065"
      end
      assert_equal({ "restricted" => 3, "research_private" => 2 }, stored.fetch("excluded_by_default"))
    end

    # The stored counts are what the tool reads (no hidden live walk): a
    # doctored row moves the payload.
    def test_status_census_follows_the_stored_override_passages
      seed_census_corpus
      Nabu::Store::SourceStats.derive!(@catalog, note: "test")
      @catalog[:source_stats].where(source_id: @private.id)
                             .update(license_override_passages_json: '[["open","lat",1]]')

      body = payload(call("nabu_status"))
      assert_equal 4, body.fetch("license_classes").fetch("open"), "only the stored lat passage moved"
      assert_equal 3, body.fetch("excluded_by_default").fetch("research_private")
    end

    # P42-r2: a catalog predating migration 019 (no source_stats tables at
    # all) still serves the full live-aggregated census — the reader
    # degrades to the pre-stats path, never crashes and never under-reports.
    def test_status_census_falls_back_to_live_aggregation_without_stats
      seed_census_corpus
      @catalog.drop_table(:source_stats_languages)
      @catalog.drop_table(:source_stats)
      refute Nabu::Store::SourceStats.available?(@catalog), "the derived table is gone (pre-019 catalog)"

      body = payload(call("nabu_status"))
      assert_equal({ "open" => 5, "odbl" => 2 }, body.fetch("license_classes"))
      assert_equal({ "restricted" => 2, "research_private" => 2 }, body.fetch("excluded_by_default"))
      assert_equal({ "grc" => 3, "en" => 1, "lat" => 1, "non" => 1, "" => 1 }, body.fetch("languages"))
      assert_equal 3, body.fetch("totals").fetch("documents")
      assert_equal 7, body.fetch("totals").fetch("passages")
    end

    # P11-10: a dictionary source (lexica) reports its entry count in status —
    # documents/passages are 0 for the reference shelf, so entries is the count
    # that stops it reading as an empty source. The totals carry the shelf sum.
    def test_status_reports_dictionary_entries_for_the_reference_shelf
      seed_corpus
      seed_shelf
      body = payload(call("nabu_status"))
      lexica = body.fetch("sources").find { |s| s.fetch("slug") == "lexica" }
      refute_nil lexica, "the lexica shelf must appear in status"
      assert_equal 0, lexica.fetch("documents")
      assert_equal 0, lexica.fetch("passages")
      assert_operator lexica.fetch("entries"), :>, 0, "the shelf's entry count must surface"
      assert_equal lexica.fetch("entries"), body.fetch("totals").fetch("dictionary_entries")
      # A passage source carries entries=0, never a nil/absent field.
      perseus = body.fetch("sources").find { |s| s.fetch("slug") == "perseus" }
      assert_equal 0, perseus.fetch("entries")
    end

    # The entry counts read the precompiled dictionary_stats rows (as the
    # command line's status and list do) — the live grouped count walked
    # every one of 7.2M entry rows per call. A source whose dictionaries
    # carry no stats rows yet is still counted live.
    def test_status_reads_entry_counts_from_dictionary_stats_and_counts_live_where_underived
      seed_corpus
      lexica = seed_shelf
      lsj = @catalog[:dictionaries].where(source_id: lexica.id).get(:id)
      @catalog[:dictionary_stats].insert(dictionary_id: lsj, slug: "lsj", source_id: lexica.id,
                                         language: "grc", entries: 900)
      other = Nabu::Store::Source.create(slug: "otherlex", name: "Other", adapter_class: "Nabu::Adapters::Lexica",
                                         license: "CC0", license_class: "open", enabled: true)
      dict = @catalog[:dictionaries].insert(source_id: other.id, slug: "other", title: "Other",
                                            language: "lat")
      @catalog[:dictionary_entries].insert(dictionary_id: dict, entry_id: "a", urn: "urn:nabu:dict:other:a",
                                           key_raw: "amo", headword: "amo", headword_folded: "amo",
                                           body: "love", content_sha256: "x", withdrawn: false)
      body = payload(call("nabu_status"))
      rows = body.fetch("sources").to_h { |s| [s.fetch("slug"), s.fetch("entries")] }
      assert_equal 900, rows.fetch("lexica"), "the stats row, not a re-count"
      assert_equal 1, rows.fetch("otherlex"), "no stats row: counted live"
      assert_equal 901, body.fetch("totals").fetch("dictionary_entries")
    end

    # P24-0: each source's dossier description (canonical/local-source →
    # source_records) rides the status payload by default — the owner's own
    # library metadata is useful context. Absent dossier = absent key.
    def test_status_serves_source_dossier_descriptions_by_default
      seed_corpus
      @catalog[:source_records].insert(slug: "perseus", kind: "description",
                                       body: "The Greek canon.", provenance: "dossier")
      body = payload(call("nabu_status"))
      perseus = body.fetch("sources").find { |s| s.fetch("slug") == "perseus" }
      assert_equal "The Greek canon.", perseus.fetch("description")
      undescribed = body.fetch("sources").find { |s| s.fetch("slug") != "perseus" }
      refute undescribed.key?("description"), "no dossier description = absent key, never a null"
    end

    # P23-3b: the registry is AUTHORITATIVE for enablement — a registry flip
    # reaches the db row only at the source's next sync, so status surfaces
    # the registry value for registered slugs. An unregistered catalog source
    # (no registry line) keeps its db value, honestly.
    def test_status_enabled_comes_from_the_registry_when_registered
      seed_corpus
      @catalog[:sources].where(slug: "perseus").update(enabled: false) # stale db row
      registry = Nabu::SourceRegistry.new([
                                            Nabu::SourceRegistry::Entry.new(
                                              slug: "perseus", adapter_class_name: "TestAdapter",
                                              wired: true, sync_policy: "manual"
                                            )
                                          ])
      body = payload(tools(registry: registry).call("nabu_status", {}))
      sources = body.fetch("sources")
      assert sources.find { |s| s.fetch("slug") == "perseus" }.fetch("enabled"),
             "registry wired: true must win over the stale db row"
      # adhoc has no registry line: the db value is all there is.
      assert sources.find { |s| s.fetch("slug") == "adhoc" }.fetch("enabled")
    end

    # P44-r3b: nabu_status's sources array defaults to the box's ENABLED set
    # (the CLI list/status default), plus the owner's own shelves; a nil set
    # (unconfigured caller) shows everything, unchanged.
    def test_status_sources_default_to_the_enabled_set
      seed_corpus
      registry = Nabu::SourceRegistry.new(
        %w[perseus adhoc].map do |slug|
          Nabu::SourceRegistry::Entry.new(slug: slug, adapter_class_name: "TestAdapter",
                                          wired: true, sync_policy: "manual")
        end
      )
      slugs = payload(tools(registry: registry, enabled_slugs: %w[perseus])
                        .call("nabu_status", {})).fetch("sources").map { |s| s.fetch("slug") }
      assert_includes slugs, "perseus", "the enabled source shows"
      refute_includes slugs, "adhoc", "a non-enabled source is hidden by default"

      all = payload(tools(registry: registry, enabled_slugs: nil)
                      .call("nabu_status", {})).fetch("sources").map { |s| s.fetch("slug") }
      assert_includes all, "adhoc", "a nil enabled set is the unfiltered pre-r3b default"
    end

    # P14-12: nabu_status surfaces the CACHED upstream-drift verdict per source
    # from the ledger — a bounded status read, never a live probe.
    def test_status_surfaces_cached_upstream_verdict
      seed_corpus
      ledger = ledger_test_db
      Nabu::Store::Probe.create(source_slug: "perseus", checked_at: Time.utc(2026, 7, 10, 12),
                                drift: "behind", license: "unchanged",
                                detail: "behind: https://github.com/acme/one")
      body = payload(tools(ledger: ledger).call("nabu_status", {}))

      perseus = body.fetch("sources").find { |s| s.fetch("slug") == "perseus" }
      upstream = perseus.fetch("upstream")
      assert_equal "behind", upstream.fetch("drift")
      assert_equal "unchanged", upstream.fetch("license")
      assert_match(/2026-07-10/, upstream.fetch("checked_at"))
      assert_match(/behind: /, upstream.fetch("detail"))
      assert_match(/never probes upstreams live/, body.fetch("note"))
    end

    # A source with no cache row (or no ledger at all) reports never_probed,
    # never a nil/absent upstream field.
    def test_status_upstream_never_probed_without_a_cache_row
      seed_corpus
      # ledger present but empty (adhoc/perseus have no probe rows)
      body = payload(tools(ledger: ledger_test_db).call("nabu_status", {}))
      perseus = body.fetch("sources").find { |s| s.fetch("slug") == "perseus" }
      assert_equal "never_probed", perseus.fetch("upstream").fetch("drift")

      # and with no ledger configured at all, still never_probed, no crash
      body2 = payload(call("nabu_status"))
      p2 = body2.fetch("sources").find { |s| s.fetch("slug") == "perseus" }
      assert_equal "never_probed", p2.fetch("upstream").fetch("drift")
    end

    # -- nabu_concord (P8-3) -------------------------------------------------------

    def test_concord_returns_kwic_rows_with_urn_language_and_license
      seed_corpus
      body = payload(call("nabu_concord", { "query" => "μηνιν", "width" => 6 }))
      rows = body.fetch("rows")
      assert_equal 1, rows.size
      row = rows.first
      assert_equal "#{@grc.urn}:1.1", row.fetch("urn")
      assert_equal "grc", row.fetch("language")
      assert_equal "open", row.fetch("license_class")
      assert_equal "perseus", row.fetch("source")
      assert_equal "μῆνιν", row.fetch("keyword"), "the pristine accented keyword"
      assert row.key?("left") && row.key?("right"), "structured KWIC context"
      assert_equal 6, body.fetch("width")
    end

    def test_concord_lemma_mode_locates_the_surface_form
      doc = make_document(urn: "urn:d:tb", title: "Treebank")
      make_passage(doc, urn: "urn:d:tb:1", text: "σὺ δὲ εἶπας.", sequence: 0,
                        lemmas: [%w[λέγω εἶπας]])
      rebuild!

      rows = payload(call("nabu_concord", { "lemma" => "λέγω" })).fetch("rows")
      assert_equal(%w[urn:d:tb:1], rows.map { |r| r.fetch("urn") })
      assert_equal "εἶπας", rows.first.fetch("keyword")
    end

    def test_concord_requires_exactly_one_of_query_and_lemma
      seed_corpus
      assert_raises(Nabu::MCP::Tools::InvalidArguments) { call("nabu_concord", {}) }
      assert_raises(Nabu::MCP::Tools::InvalidArguments) do
        call("nabu_concord", { "query" => "a", "lemma" => "b" })
      end
    end

    def test_concord_truncates_at_the_limit_with_an_honest_note
      doc = make_document(urn: "urn:d:many")
      12.times { |i| make_passage(doc, urn: "urn:d:many:#{i}", text: "aurora venit", sequence: i) }
      rebuild!

      body = payload(call("nabu_concord", { "query" => "aurora", "limit" => 5 }))
      assert_equal 5, body.fetch("rows").size
      assert_match(/showing 5/i, body.fetch("note"))
      assert_match(/more/i, body.fetch("note"))
    end

    def test_concord_hides_research_private_rows_by_default
      seed_corpus
      body = payload(call("nabu_concord", { "query" => "αειδε" }))
      urns = body.fetch("rows").map { |r| r.fetch("urn") }
      refute_includes urns, "urn:nabu:adhoc:notes:1"
      refute_match(/μυστικον/, JSON.generate(body), "no private text leaks")
    end

    def test_concord_include_restricted_opts_in
      seed_corpus
      body = payload(call("nabu_concord", { "query" => "μυστικον", "include_restricted" => true }))
      assert_equal(%w[urn:nabu:adhoc:notes:1], body.fetch("rows").map { |r| r.fetch("urn") })
      assert_equal "research_private", body.fetch("rows").first.fetch("license_class")
    end

    def test_concord_no_match_carries_a_coverage_hint
      seed_corpus
      body = payload(call("nabu_concord", { "query" => "nonexistentword" }))
      assert_empty body.fetch("rows")
      assert_match(/grc/, body.fetch("coverage"))
    end

    # The page: the total, a sort, a reproducible sample, the manifest, a
    # serialized export and the filters nabu_search shares.
    def test_concord_counts_the_total_past_the_limit
      doc = make_document(urn: "urn:d:many")
      12.times { |i| make_passage(doc, urn: "urn:d:many:#{i.to_s.rjust(2, '0')}", text: "aurora venit", sequence: i) }
      rebuild!

      body = payload(call("nabu_concord", { "query" => "aurora", "limit" => 5 }))
      assert_equal 12, body.fetch("total")
      assert_equal false, body.fetch("total_bounded")
      assert_match(/of 12 matching passages/, body.fetch("note"))
    end

    # by_century: every dated document attesting the query per century, and
    # for one prefix the matching words per million words of the century
    # (the denominator rows stand in for the builder's).
    def test_concord_by_century_gives_words_per_million
      doc = make_document(urn: "urn:d:strat")
      make_passage(doc, urn: "urn:d:strat:1", text: "ὁ στρατηγὸς καὶ οἱ στρατηγοί", sequence: 0)
      @catalog[:document_axes].insert(document_id: doc.id, not_before: 120, not_after: 140, axis_source: "hgv")
      rebuild!
      @catalog[:century_words].insert(century: 2, document_language: "grc", language: "grc", license_class: "open",
                                      source_id: @open.id, documents: 1, passages: 1, words: 4_000)

      block = payload(call("nabu_concord", { "query" => "στρατηγ*", "lang" => "grc", "by_century" => true }))
              .fetch("by_century")
      assert_equal [{ "century" => "2nd c. CE", "documents" => 1, "words" => 2, "century_words" => 4_000,
                      "per_million" => 500.0 }], block.fetch("centuries")
      assert_match(/matching words \(στρατηγ\*; a repeat counted each time\) ÷ every word/, block.fetch("per_million"))
      plain = payload(call("nabu_concord", { "query" => "στρατηγ*" }))
      refute plain.key?("by_century"), "asked for only"
    end

    # A document dated over six centuries is counted in `not_placed`, never
    # among the centuries; total_documents holds it.
    def test_concord_by_century_keeps_the_documents_placed_in_no_century_apart
      dated = make_document(urn: "urn:d:ind")
      make_passage(dated, urn: "urn:d:ind:1", text: "ἰνδικτίωνος τρίτης", sequence: 0)
      @catalog[:document_axes].insert(document_id: dated.id, not_before: 350, not_after: 360, axis_source: "hgv")
      wide = make_document(urn: "urn:d:wide")
      make_passage(wide, urn: "urn:d:wide:1", text: "ἰνδικτίωνος", sequence: 0)
      @catalog[:document_axes].insert(document_id: wide.id, not_before: 1, not_after: 600, axis_source: "hgv")
      rebuild!

      block = payload(call("nabu_concord", { "query" => "ἰνδικτ*", "by_century" => true })).fetch("by_century")
      assert_equal [{ "century" => "4th c. CE", "documents" => 1 }], block.fetch("centuries")
      placed = block.fetch("not_placed")
      assert_equal ["not placed in a century", 1], placed.values_at("row", "documents")
      assert_match(/a range over two centuries/, placed.fetch("why"))
      assert_equal 2, block.fetch("total_documents")
    end

    # The concordance's whole answer follows one placement rule: its
    # by_century table is the command's (Query::Century), and the lines it
    # reads — their tally by century and each line's own century — never
    # put in a century a document that table places in none: a papyrus
    # dated 1–600, and a work the TLG canon marks doubtful ("[Sp.?]").
    def test_concord_places_its_lines_and_its_tally_as_its_by_century_table
      canon = Nabu::Store::Source.create(slug: "cllg-freed", name: "C", adapter_class: "T", license_class: "open")
      herodian = make_document(source: canon, urn: "urn:cts:greekLit:tlg0087.tlg036.cllg-grc1")
      herodian.update(metadata_json: JSON.generate(
        "tlg" => "tlg0087.tlg036", "work_title" => "Partitiones",
        "description" => "Aelius Herodianus et Pseudo-Herodianus Gramm., Rhet. (c. A.D. 2), Partitiones " \
                         "(+ Ἐπιμερισμοί) [Sp.?] (e codd. Paris. 2543 % 2570) (0087: 036)"
      ))
      make_passage(herodian, urn: "urn:cts:greekLit:tlg0087.tlg036.cllg-grc1:50", text: "ἴνδικτος", sequence: 0)
      @catalog[:document_axes].insert(document_id: herodian.id, not_before: 101, not_after: 200,
                                      axis_source: "cllg-freed", date_class: "composition")
      wide = make_document(urn: "urn:nabu:ddbdp:sb:30:17451")
      make_passage(wide, urn: "urn:nabu:ddbdp:sb:30:17451:1", text: "ἰνδικτίωνος", sequence: 0)
      @catalog[:document_axes].insert(document_id: wide.id, not_before: 1, not_after: 600, axis_source: "hgv")
      dated = make_document(urn: "urn:nabu:ddbdp:p:1")
      make_passage(dated, urn: "urn:nabu:ddbdp:p:1:1", text: "ἰνδικτίωνος τρίτης", sequence: 0)
      @catalog[:document_axes].insert(document_id: dated.id, not_before: 350, not_after: 360, axis_source: "hgv")
      rebuild!

      body = payload(call("nabu_concord", { "query" => "ἰνδικτ*", "lang" => "grc", "by_century" => true }))
      block = body.fetch("by_century")
      command = Nabu::Query::Century.new(catalog: @catalog, fulltext: @fulltext).run(query: "ἰνδικτ*", lang: "grc")
      assert_equal(command.buckets.map { |b| { "century" => b.label, "documents" => b.documents } },
                   block.fetch("centuries"))
      assert_equal [command.unplaced.label, command.unplaced.documents],
                   block.fetch("not_placed").values_at("row", "documents")
      assert_equal [{ "century" => "4th c. CE", "passages" => 1 },
                    { "century" => "not placed in a century", "passages" => 2 }],
                   body.fetch("counts").fetch("century")
      lines = body.fetch("rows").to_h { |row| [row.fetch("urn"), row.fetch("date").fetch("century")] }
      assert_equal({ "urn:cts:greekLit:tlg0087.tlg036.cllg-grc1:50" => "not placed in a century",
                     "urn:nabu:ddbdp:sb:30:17451:1" => "not placed in a century",
                     "urn:nabu:ddbdp:p:1:1" => "4th c. CE" }, lines)
      refute_match(/"century":"(1st|2nd) c\. CE"/, JSON.generate(body))
    end

    def test_concord_by_century_says_why_a_rate_is_absent
      doc = make_document(urn: "urn:d:strat")
      make_passage(doc, urn: "urn:d:strat:1", text: "ὁ στρατηγὸς", sequence: 0)
      @catalog[:document_axes].insert(document_id: doc.id, not_before: 120, not_after: 140, axis_source: "hgv")
      rebuild!

      block = payload(call("nabu_concord", { "query" => "στρατηγ*", "by_century" => true })).fetch("by_century")
      assert_equal [{ "century" => "2nd c. CE", "documents" => 1 }], block.fetch("centuries")
      assert_match(/not built in this library yet/, block.fetch("note"))
      assert_raises(Nabu::MCP::Tools::InvalidArguments) do
        call("nabu_concord", { "query" => "στρατηγ*", "by_century" => true, "source" => "perseus" })
      end
    end

    def test_concord_sorts_by_the_word_after_the_keyword
      doc = make_document(urn: "urn:d:sort")
      make_passage(doc, urn: "urn:d:sort:1", text: "aurora venit", sequence: 0)
      make_passage(doc, urn: "urn:d:sort:2", text: "aurora abiit", sequence: 1)
      rebuild!

      body = payload(call("nabu_concord", { "query" => "aurora", "sort" => "right1" }))
      assert_equal(%w[urn:d:sort:2 urn:d:sort:1], body.fetch("rows").map { |r| r.fetch("urn") })
      assert_equal "right1", body.fetch("sort")
    end

    def test_concord_the_same_seed_draws_the_same_sample
      doc = make_document(urn: "urn:d:many")
      12.times { |i| make_passage(doc, urn: "urn:d:many:#{i.to_s.rjust(2, '0')}", text: "aurora venit", sequence: i) }
      rebuild!

      first = payload(call("nabu_concord", { "query" => "aurora", "sample" => 3, "seed" => 5 }))
      again = payload(call("nabu_concord", { "query" => "aurora", "sample" => 3, "seed" => 5 }))
      assert_equal 3, first.fetch("rows").size
      assert_equal first.fetch("rows"), again.fetch("rows")
      assert_equal 5, first.fetch("seed")
      assert_raises(Nabu::MCP::Tools::InvalidArguments) { call("nabu_concord", { "query" => "aurora", "seed" => 5 }) }
    end

    def test_concord_carries_a_manifest_and_serializes_on_request
      seed_corpus
      body = payload(call("nabu_concord", { "query" => "μηνιν", "format" => "jsonl" }))
      manifest = body.fetch("manifest")
      assert_equal "μηνιν", manifest.fetch("query")
      assert_equal 1, manifest.fetch("total")
      assert_equal Date.today.iso8601, manifest.fetch("date")
      assert_equal "jsonl", manifest.fetch("format")
      assert_equal "μῆνιν", JSON.parse(body.fetch("export").lines.first).fetch("keyword")
    end

    def test_concord_takes_the_source_filter
      seed_corpus
      body = payload(call("nabu_concord", { "query" => "αειδε", "source" => "perseus" }))
      assert_equal 2, body.fetch("total"), "the private source's line stays out"
    end

    # Each row carries its document's date in nabu_search's hit shape
    # (span, basis, century), so a page labels a line as it labels a hit.
    def test_concord_rows_carry_the_document_date_in_the_search_shape
      seed_dated_lemma_corpus
      rows = payload(call("nabu_concord", { "query" => "κυριε" })).fetch("rows")
      dates = rows.to_h { |row| [row.fetch("urn"), row.fetch("date")] }
      assert_equal "5th c. BCE", dates.fetch("urn:d:old:1").fetch("century")
      assert_equal "composition", dates.fetch("urn:d:old:1").fetch("basis")
      assert_equal "2nd c. CE", dates.fetch("urn:d:young:1").fetch("century")
      refute_nil dates.fetch("urn:d:young:1").fetch("span")
    end

    # The counts over the matches read, by language, century and source:
    # what a reader sees above the lines before reading them.
    def test_concord_counts_the_matches_read_by_language_century_and_source
      seed_dated_lemma_corpus
      undated = make_document(urn: "urn:d:undated", title: "Undated")
      make_passage(undated, urn: "urn:d:undated:1", text: "κύριε ἐλέησον", sequence: 0)
      rebuild!

      counts = payload(call("nabu_concord", { "query" => "κυριε", "limit" => 1 })).fetch("counts")
      assert_equal 3, counts.fetch("over"), "every match read is counted, not the one line shown"
      assert_equal true, counts.fetch("complete")
      assert_equal [{ "language" => "grc", "passages" => 3 }], counts.fetch("language")
      assert_equal [{ "source" => "perseus", "passages" => 3 }], counts.fetch("source")
      assert_equal [{ "century" => "5th c. BCE", "passages" => 1 }, { "century" => "2nd c. CE", "passages" => 1 },
                    { "century" => nil, "passages" => 1 }], counts.fetch("century"),
                   "centuries in time order, the undated last"
    end

    # offset pages through the lines in their order (the matches read).
    def test_concord_offset_pages_the_rows
      doc = make_document(urn: "urn:d:many")
      12.times { |i| make_passage(doc, urn: "urn:d:many:#{i.to_s.rjust(2, '0')}", text: "aurora venit", sequence: i) }
      rebuild!

      body = payload(call("nabu_concord", { "query" => "aurora", "limit" => 5, "offset" => 10 }))
      assert_equal(%w[urn:d:many:10 urn:d:many:11], body.fetch("rows").map { |r| r.fetch("urn") })
      assert_equal 10, body.fetch("offset")
      assert_match(/11–12 of 12/, body.fetch("note"))
      middle = payload(call("nabu_concord", { "query" => "aurora", "limit" => 5, "offset" => 5 }))
      assert_equal(%w[urn:d:many:05 urn:d:many:06 urn:d:many:07 urn:d:many:08 urn:d:many:09],
                   middle.fetch("rows").map { |r| r.fetch("urn") })
      assert_match(/6–10 of 12/, middle.fetch("note"))
      assert_raises(Nabu::MCP::Tools::InvalidArguments) do
        call("nabu_concord", { "query" => "aurora", "sample" => 3, "offset" => 5 })
      end
    end

    # A lemma concordance takes nabu_search's document filters, with the
    # meaning they have on a lemma search (seed_dated_lemma_corpus: old,
    # 450–400 BCE by composition; young, 101–200 CE, Oxyrhynchus,
    # funerary/epitaph, lect grc~latn).
    def concord_lemma_urns(arguments, rig: nil)
      result = (rig || tools).call("nabu_concord", { "lemma" => "λέγω" }.merge(arguments))
      payload(result).fetch("rows").map { |row| row.fetch("urn") }
    end

    def test_concord_lemma_takes_the_date_window_and_date_basis
      seed_dated_lemma_corpus
      body = payload(call("nabu_concord", { "lemma" => "λέγω", "from" => -500, "to" => -300 }))
      assert_equal(%w[urn:d:old:1], body.fetch("rows").map { |row| row.fetch("urn") })
      assert_equal "εἶπας", body.fetch("rows").first.fetch("keyword")
      assert_equal 1, body.fetch("total")
      assert_equal %w[urn:d:young:1], concord_lemma_urns({ "century" => 2 })
      assert_equal %w[urn:d:old:1], concord_lemma_urns({ "date_basis" => "composition" })
    end

    # Past the pool (shrunk to one line) a lemma's total stays exact, the
    # classes the tool holds out by default counted apart and taken off.
    def test_concord_lemma_total_past_the_pool_is_exact_with_the_held_classes_off
      seed_dated_lemma_corpus
      private_doc = make_document(source: @private, urn: "urn:d:private", title: "Notes")
      make_passage(private_doc, urn: "urn:d:private:1", text: "λέγειν", sequence: 0, lemmas: [%w[λέγω λέγειν]])
      rebuild!
      original = Nabu::Query::Concord.instance_method(:page)
      Nabu::Query::Concord.define_method(:page) { |*args, **opts| original.bind_call(self, *args, **opts, pool: 1) }

      body = payload(call("nabu_concord", { "lemma" => "λέγω" }))
      assert_equal 1, body.fetch("rows").size
      assert_equal 2, body.fetch("total"), "the private attestation is held out of the total too"
      assert_equal false, body.fetch("total_bounded")
      assert_match(/of 2 matching passages/, body.fetch("note"))
      opted = payload(call("nabu_concord", { "lemma" => "λέγω", "include_restricted" => true }))
      assert_equal 3, opted.fetch("total")
    ensure
      Nabu::Query::Concord.define_method(:page, original) if original
    end

    # The text path likewise: the index has no licence column, the held
    # classes are read per source off the source stats.
    def test_concord_text_total_past_the_pool_is_exact_with_the_held_classes_off
      seed_dated_lemma_corpus
      private_doc = make_document(source: @private, urn: "urn:d:private", title: "Notes")
      make_passage(private_doc, urn: "urn:d:private:1", text: "κύριε", sequence: 0)
      rebuild!
      Nabu::Store::SourceStats.derive!(@catalog, note: "test")
      original = Nabu::Query::Concord.instance_method(:page)
      Nabu::Query::Concord.define_method(:page) { |*args, **opts| original.bind_call(self, *args, **opts, pool: 1) }

      body = payload(call("nabu_concord", { "query" => "κυριε" }))
      assert_equal 2, body.fetch("total"), "the private line is held out of the total too"
      assert_equal false, body.fetch("total_bounded")
      assert_equal 3, payload(call("nabu_concord", { "query" => "κυριε", "include_restricted" => true })).fetch("total")
    ensure
      Nabu::Query::Concord.define_method(:page, original) if original
    end

    def test_concord_lemma_takes_the_place
      seed_dated_lemma_corpus
      assert_equal %w[urn:d:young:1], concord_lemma_urns({ "place" => "oxyrhynch%" })
    end

    def test_concord_lemma_takes_the_kind_and_facets
      seed_dated_lemma_corpus
      assert_equal %w[urn:d:young:1], concord_lemma_urns({ "kind" => "funerary" })
      assert_equal %w[urn:d:young:1], concord_lemma_urns({ "facets" => { "kind" => "funerary%" } })
      assert_empty concord_lemma_urns({ "kind" => "letter" })
    end

    def test_concord_lemma_takes_the_lect_and_script
      seed_dated_lemma_corpus
      assert_equal %w[urn:d:young:1], concord_lemma_urns({ "lect" => "grc~latn" }, rig: tools(lects: lects))
      assert_equal %w[urn:d:young:1], concord_lemma_urns({ "script" => "latn" })
    end

    def test_concord_lemma_sorted_by_date_reads_oldest_first
      seed_dated_lemma_corpus
      assert_equal %w[urn:d:old:1 urn:d:young:1], concord_lemma_urns({ "sort" => "date" })
    end

    # The text path is unchanged under the same filters.
    def test_concord_text_path_takes_the_same_filters
      seed_dated_lemma_corpus
      body = payload(call("nabu_concord", { "query" => "κυριε", "from" => -500, "to" => -300 }))
      assert_equal(%w[urn:d:old:1], body.fetch("rows").map { |row| row.fetch("urn") })
      body = payload(call("nabu_concord", { "query" => "κυριε", "kind" => "funerary" }))
      assert_equal(%w[urn:d:young:1], body.fetch("rows").map { |row| row.fetch("urn") })
    end

    def test_concord_holds_restricted_rows_out_of_the_total_too
      seed_corpus
      body = payload(call("nabu_concord", { "query" => "αειδε" }))
      assert_equal 2, body.fetch("total"), "the research_private line is neither shown nor counted"
    end

    # -- nabu_define (P11-4) -----------------------------------------------------

    # The real lexica fixtures, loaded through the real DictionaryLoader.
    def seed_shelf(source: @open)
      lexica = Nabu::Store::Source.create(
        slug: "lexica", name: "Perseus Lexica", adapter_class: "Nabu::Adapters::Lexica",
        license: "CC BY-SA 4.0", license_class: source.license_class, enabled: true
      )
      Nabu::Store::DictionaryLoader.new(db: @catalog, source: lexica)
                                   .load_from(Nabu::Adapters::Lexica.new,
                                              workdir: Nabu::TestSupport.fixtures("lexica"))
      lexica
    end

    # The stdio server hands every slot as a lazy opener (a Proc resolved
    # per call); a define MISS must still answer with the shelf note —
    # the miss path once read the raw slot and killed the whole server.
    def test_define_miss_answers_through_a_lazy_catalog_slot
      seed_shelf
      rig = tools(catalog: -> { @catalog })
      miss = payload(rig.call("nabu_define", { "lemma" => "zzzznotaword" }))
      assert_equal [], miss.fetch("entries")
      assert_match(/no dictionary entry/, miss.fetch("note"))
    end

    # P59-3: nabu_define's shelf-grain lect scope. lsj's grc resolves to
    # identity grc — under "grc", never under "lat"; the module absent is a
    # clean InvalidArguments.
    def test_define_lect_scopes_shelves_and_requires_the_module
      seed_shelf
      rig = tools(lects: lects)
      hits = payload(rig.call("nabu_define", { "lemma" => "μῆνις", "lect" => "grc" })).fetch("entries")
      assert_equal ["lsj"], hits.map { |e| e.fetch("dictionary") }.uniq

      miss = payload(rig.call("nabu_define", { "lemma" => "μῆνις", "lect" => "lat" }))
      assert_empty miss.fetch("entries", []), "a grc shelf never scopes under lat"

      error = assert_raises(Nabu::MCP::Tools::InvalidArguments) do
        call("nabu_define", { "lemma" => "μῆνις", "lect" => "grc" })
      end
      assert_match(/nabu-lects module not synced/, error.message)
    end

    # The define → reference-scan bridge: a BDB print-page citation carries
    # a present-only `scan` object (status, the show-able urn, leaf,
    # pointer wording) when the scan_anchors table claims it; without the
    # table the citation payload is byte-identical to before.
    def seed_bdb_shelf
      hebrew = Nabu::Store::Source.create(slug: "hebrew-lexicon", name: "OSHB Hebrew Lexicon",
                                          adapter_class: "Nabu::Adapters::HebrewLexicon",
                                          license_class: "attribution", enabled: true)
      Nabu::Store::DictionaryLoader.new(db: @catalog, source: hebrew)
                                   .load_from(Nabu::Adapters::HebrewLexicon.new,
                                              workdir: Nabu::TestSupport.fixtures("hebrew-lexicon"))
    end

    def bdb_scan_table(item: "urn:nabu:local-library:dictionaries:bdb-1906", leaf_offset: 16)
      Nabu::Query::ScanAnchors.new(
        "works" => { "bdb" => { "title" => "BDB", "pattern" => '\ABDB p\. (?<page>\d+)\z',
                                "item" => item, "leaf_offset" => leaf_offset } }
      )
    end

    def bdb_citation(rig)
      entries = payload(rig.call("nabu_define", { "lemma" => "ברא", "limit" => 10 })).fetch("entries")
      entries.find { |e| e.fetch("urn") == "urn:nabu:dict:bdb:b.cw.aa" }.fetch("citations").first
    end

    def test_define_citation_carries_the_scan_anchor
      seed_bdb_shelf
      scan = make_document(source: @private, urn: "urn:nabu:local-library:dictionaries:bdb-1906",
                           title: "BDB 1906", language: "eng")
      make_passage(scan, urn: "#{scan.urn}:p151", text: "ברא", sequence: 151, language: "eng")
      citation = bdb_citation(Nabu::MCP::Tools.new(catalog: @catalog, fulltext: @fulltext,
                                                   scan_anchors: bdb_scan_table))
      assert_equal "BDB p. 135", citation.fetch("label")
      assert_nil citation.fetch("resolved_urn")
      assert_equal({ "status" => "anchored", "urn" => "#{scan.urn}:p151", "leaf" => 151, "page" => 135,
                     "pointer" => "#{scan.urn}:p151 (scan leaf 151)" },
                   citation.fetch("scan").slice("status", "urn", "leaf", "page", "pointer"))
    end

    def test_define_scan_absent_is_an_honest_hint
      seed_bdb_shelf
      citation = bdb_citation(Nabu::MCP::Tools.new(catalog: @catalog, fulltext: @fulltext,
                                                   scan_anchors: bdb_scan_table))
      assert_equal "not_held", citation.fetch("scan").fetch("status")
      assert_nil citation.fetch("scan").fetch("urn")
      assert_match(/not held/, citation.fetch("scan").fetch("pointer"))
    end

    def test_define_without_the_table_keeps_the_citation_shape
      seed_bdb_shelf
      assert_equal({ "label" => "BDB p. 135", "resolved_urn" => nil }, bdb_citation(tools))
    end

    # A dictionary urn through nabu_show answers the define payload — the
    # scan anchor rides there too.
    def test_show_of_a_dictionary_urn_carries_the_scan_anchor
      seed_bdb_shelf
      rig = Nabu::MCP::Tools.new(catalog: @catalog, fulltext: @fulltext, scan_anchors: bdb_scan_table)
      shown = payload(rig.call("nabu_show", { "urn" => "urn:nabu:dict:bdb:b.cw.aa" }))
      assert_equal "not_held", shown.fetch("citations").first.fetch("scan").fetch("status")
    end

    # The entry-facet filter (the CLI's define --facet parity): an object of
    # name → pattern narrowing the lookup; the payload shape is unchanged.
    def test_define_facets_narrow_the_lookup
      seed_shelf
      entry_id = @catalog[:dictionary_entries].where(headword: "μῆνις").get(:id)
      source_id = @catalog[:sources].where(slug: "lexica").get(:id)
      value_id = @catalog[:entry_facet_values].insert(source_id: source_id, facet: "domain", value: "emotion")
      @catalog[:entry_facets].insert(value_id: value_id, entry_id: entry_id)

      plain = payload(call("nabu_define", { "lemma" => "μῆνις" })).fetch("entries")
      hits = payload(call("nabu_define", { "lemma" => "μῆνις", "facets" => { "domain" => "Emot%" } }))
             .fetch("entries")
      assert_equal plain, hits, "a matching facet keeps the entry — payload byte-identical"
      miss = payload(call("nabu_define", { "lemma" => "μῆνις", "facets" => { "domain" => "law" } }))
      assert_empty miss.fetch("entries")
      assert_raises(Nabu::MCP::Tools::InvalidArguments) do
        call("nabu_define", { "lemma" => "μῆνις", "facets" => { "domain" => "" } })
      end
      assert Nabu::MCP::Tools::DEFINE_SCHEMA.fetch(:properties).key?(:facets), "schema-documented, additive"
    end

    def test_define_returns_entries_with_license_labels_and_resolved_citations
      seed_shelf
      iliad = make_document(urn: "urn:cts:greekLit:tlg0012.tlg001.perseus-grc2")
      make_passage(iliad, urn: "#{iliad.urn}:1.1", text: "μῆνιν ἄειδε θεά", sequence: 0)

      entries = payload(call("nabu_define", { "lemma" => "μῆνις" })).fetch("entries")
      assert_equal 1, entries.size
      entry = entries.first
      assert_equal "μῆνις", entry.fetch("headword")
      assert_equal "lsj", entry.fetch("dictionary")
      assert_equal "open", entry.fetch("license_class")
      assert_equal "lexica", entry.fetch("source")
      assert_equal "wrath", entry.fetch("gloss")
      iliad_cite = entry.fetch("citations").find { |c| c.fetch("label") == "Il. 1.1" }
      assert_equal "#{iliad.urn}:1.1", iliad_cite.fetch("resolved_urn")
      unresolved = entry.fetch("citations").find { |c| c.fetch("label").start_with?("Pl. R.") }
      assert_nil unresolved.fetch("resolved_urn")
    end

    # P123-1: LSJ's <xr> pointers ride the payload as crossrefs; none of
    # λόγος's targets is a fixture headword, so every one is honest text
    # (resolved_urn null); a pointer-less entry carries no crossrefs key.
    def test_define_carries_crossrefs_verbatim_when_unresolved
      seed_shelf
      logos = payload(call("nabu_define", { "lemma" => "λόγος" })).fetch("entries").first
      crossrefs = logos.fetch("crossrefs")
      assert_includes crossrefs, { "kind" => "equals", "label" => "= μῦθος", "resolved_urn" => nil }
      # 5 <xr> pointers + the 7 base words its in-sense <etym> tags name.
      assert_equal({ "etym" => 7, "other" => 5 },
                   crossrefs.group_by { |c| c.fetch("kind") == "etym" ? "etym" : "other" }.transform_values(&:size))
      assert_includes crossrefs, { "kind" => "etym", "label" => "etym ἐπιστήμη", "resolved_urn" => nil }
      menis = payload(call("nabu_define", { "lemma" => "μῆνις" })).fetch("entries").first
      refute menis.key?("crossrefs")
    end

    # The attestations of ONE sense: an entry whose dictionary numbers its
    # senses carries `senses` — each sense holding a held citation (or
    # leading to one) with its numeral, path, gloss and its own held
    # passages, in the dictionary's order. Additive: `citations` stands.
    def test_define_carries_the_held_citations_sense_by_sense
      seed_shelf
      hdt = make_document(urn: "urn:cts:greekLit:tlg0016.tlg001.perseus-grc2")
      make_passage(hdt, urn: "#{hdt.urn}:3.142", text: "λόγον δώσεις", sequence: 0)
      iliad = make_document(urn: "urn:cts:greekLit:tlg0012.tlg001.perseus-grc2")
      make_passage(iliad, urn: "#{iliad.urn}:15.393", text: "τὸν ἔτερπε λόγοις", sequence: 0)

      logos = payload(call("nabu_define", { "lemma" => "λόγος" })).fetch("entries").first
      senses = logos.fetch("senses")
      assert_equal(%w[I I.1 VI VI.a], senses.map { |sense| sense.fetch("path") })
      assert_equal({ "label" => "I", "path" => "I", "level" => 2, "gloss" => "computation, reckoning",
                     "citations" => [] }, senses.first)
      assert_equal [{ "label" => "Hdt. 3.142", "resolved_urn" => "#{hdt.urn}:3.142" }],
                   senses[1].fetch("citations")
      assert_equal "#{iliad.urn}:15.393", senses.last.fetch("citations").first.fetch("resolved_urn")
      refute_empty logos.fetch("citations")
      menis = payload(call("nabu_define", { "lemma" => "μῆνις" })).fetch("entries").first
      refute menis.key?("senses"), "no held citation, no senses key"
    end

    def test_define_truncates_long_bodies_with_an_honest_note
      seed_shelf
      entry = payload(call("nabu_define", { "lemma" => "λόγος" })).fetch("entries").first
      assert_operator entry.fetch("body").length, :<=, Nabu::MCP::Tools::DEFINE_BODY_CAP + 1
      assert entry.fetch("body_truncated")
      assert_match(/nabu define/, entry.fetch("note"), "the note points at the unbounded CLI surface")
    end

    def test_define_requires_a_lemma
      assert_raises(Nabu::MCP::Tools::InvalidArguments) { call("nabu_define", {}) }
    end

    # -- the define lang set is live-derived (P35-6 L4 GENERALIZE) -------------
    # The P11 hardcoded-list lesson, closing its last survivor: the advertised
    # and accepted dictionary languages come from the catalog's dictionaries
    # table at serve time — a newly synced shelf appears with zero code change.

    # The nabu_define lang enum as tools/list serves it right now.
    def define_lang_enum
      tools.definitions.find { |tool| tool[:name] == "nabu_define" }
                       .fetch(:inputSchema).dig(:properties, :lang, :enum)
    end

    def test_define_advertises_and_accepts_catalog_derived_languages
      @catalog[:dictionaries].insert(source_id: @open.id, slug: "mw",
                                     title: "Monier-Williams", language: "san")

      schema = tools.definitions.find { |tool| tool[:name] == "nabu_define" }.fetch(:inputSchema)
      assert_includes schema.dig(:properties, :lang, :enum), "san",
                      "a newly synced shelf language must be advertised, not invisible"

      result = call("nabu_define", { "lemma" => "dharma", "lang" => "san" })
      refute result[:isError], "a catalog-held shelf language must be accepted"

      error = assert_raises(Nabu::MCP::Tools::InvalidArguments) do
        call("nabu_define", { "lemma" => "x", "lang" => "zz" })
      end
      assert_match(/san/, error.message, "the rejection names the LIVE shelf set, not a frozen list")
    end

    def test_define_schema_degrades_without_a_catalog
      schema = tools(catalog: nil).definitions.find { |tool| tool[:name] == "nabu_define" }
                                              .fetch(:inputSchema)
      assert_nil schema.dig(:properties, :lang, :enum),
                 "no catalog — no shelf set to advertise; lang stays free-form rather than lying"
    end

    def test_define_no_match_is_informative
      seed_shelf
      result = call("nabu_define", { "lemma" => "βλαβλα" })
      refute result[:isError]
      assert_match(/no dictionary entry/i, payload(result).fetch("note"))
    end

    # A Greek word no dictionary holds and the Greek lemma bank knows: the
    # miss carries the bank's record, as the command line prints it.
    def test_define_greek_miss_carries_the_lemma_bank_record
      seed_shelf
      Dir.mktmpdir do |dir|
        canonical = File.join(dir, "canonical")
        FileUtils.mkdir_p(File.join(canonical, "ligre", "ttl"))
        FileUtils.cp(File.join(Nabu::TestSupport.fixtures("ligre"), "ttl", "ligre_lemmabank.ttl"),
                     File.join(canonical, "ligre", "ttl", "ligre_lemmabank.ttl"))
        shelf = Nabu::Query::FormTables::Shelf.new(path: File.join(dir, "form-tables.sqlite3"),
                                                   canonical_dir: canonical)
        Nabu::Query::FormTables.ensure!(path: shelf.path, canonical_dir: canonical, lanes: %w[grc])
        original = Nabu::Query::FormTables.method(:load_default)
        Nabu::Query::FormTables.define_singleton_method(:load_default) { |*, **| shelf }
        begin
          miss = payload(call("nabu_define", { "lemma" => "αὐτοκράτωρ" }))
        ensure
          Nabu::Query::FormTables.define_singleton_method(:load_default, original)
        end
        assert_equal [], miss.fetch("entries")
        assert_equal [{ "form" => "αὐτοκράτωρ", "pos" => "noun", "gender" => "masculine",
                        "ligre_id" => "https://w3id.org/ligre/data/id/lemma/15308" }], miss.fetch("lemma_bank")
        assert_match(/the Greek lemma bank \(LiGre\) holds it: αὐτοκράτωρ, noun, masculine/, miss.fetch("note"))
      end
    end

    # P12-3: the Old English shelf — content_kind inheritance made concrete on
    # the MCP surface: nabu_define reaches Bosworth-Toller through the same
    # tool, lang=ang is a legal shelf filter, and the ASCII folded form
    # (aethele) reaches the æðele entry.
    def test_define_covers_the_old_english_shelf
      bt = Nabu::Store::Source.create(
        slug: "bosworth-toller", name: "Bosworth-Toller",
        adapter_class: "Nabu::Adapters::BosworthToller",
        license: "CC BY 4.0", license_class: "attribution", enabled: true
      )
      Nabu::Store::DictionaryLoader.new(db: @catalog, source: bt)
                                   .load_from(Nabu::Adapters::BosworthToller.new,
                                              workdir: Nabu::TestSupport.fixtures("bosworth-toller"))

      entries = payload(call("nabu_define", { "lemma" => "aethele", "lang" => "ang" })).fetch("entries")
      assert_equal 1, entries.size
      entry = entries.first
      assert_equal "æðele", entry.fetch("headword")
      assert_equal "bosworth-toller", entry.fetch("dictionary")
      assert_equal "noble", entry.fetch("gloss")
      assert_equal "attribution", entry.fetch("license_class")
      # P123-1: B-T's references mint verbatim citations; with no ASPR in
      # this catalog none resolves (honest misses, never invented links).
      citations = entry.fetch("citations")
      assert_includes citations, { "label" => "Gen. 1182", "resolved_urn" => nil }
      assert(citations.all? { |c| c.fetch("resolved_urn").nil? })
      assert_includes define_lang_enum, "ang", "the live-derived enum advertises the synced shelf"
    end

    # P13-10: the OCS shelf — nabu_define reaches Wiktionary-OCS through the
    # same tool, lang=chu is a legal shelf filter, the Cyrillic headword
    # resolves via the generic chu fold, and the etymology (the reconstruction
    # seed) rides in the body.
    def test_define_covers_the_ocs_shelf
      wk = Nabu::Store::Source.create(
        slug: "wiktionary-cu", name: "Wiktionary OCS (kaikki.org)",
        adapter_class: "Nabu::Adapters::WiktionaryCu",
        license: "CC-BY-SA + GFDL", license_class: "attribution", enabled: true
      )
      Nabu::Store::DictionaryLoader.new(db: @catalog, source: wk)
                                   .load_from(Nabu::Adapters::WiktionaryCu.new,
                                              workdir: Nabu::TestSupport.fixtures("wiktionary-cu"))

      entries = payload(call("nabu_define", { "lemma" => "богъ", "lang" => "chu" })).fetch("entries")
      assert_equal 1, entries.size
      entry = entries.first
      assert_equal "богъ", entry.fetch("headword")
      assert_equal "wiktionary-cu", entry.fetch("dictionary")
      assert_equal "god", entry.fetch("gloss")
      assert_equal "attribution", entry.fetch("license_class")
      assert_includes entry.fetch("body"), "Inherited from Proto-Slavic *bogъ.",
                      "the etymology chain must survive into the MCP body"
      assert_empty entry.fetch("citations"), "Wiktionary quotes are unanchored — citations start empty"
      assert_includes define_lang_enum, "chu", "the live-derived enum advertises the synced shelf"
    end

    def test_define_withholds_restricted_dictionaries_by_default
      seed_shelf(source: @private)
      result = call("nabu_define", { "lemma" => "μῆνις" })
      assert_empty payload(result).fetch("entries")
      revealed = payload(call("nabu_define", { "lemma" => "μῆνις", "include_restricted" => true }))
      assert_equal 1, revealed.fetch("entries").size
    end

    # -- the declared ranking (config/define_ranking.yml) ----------------------

    def shelf_row(slug, headword, entry_id:, gloss:, language:)
      dict = @catalog[:dictionaries].where(slug: slug).get(:id) ||
             @catalog[:dictionaries].insert(source_id: @open.id, slug: slug, title: slug, language: language)
      @catalog[:dictionary_entries].insert(
        dictionary_id: dict, urn: "urn:nabu:dict:#{slug}:#{entry_id}", entry_id: entry_id, key_raw: headword,
        headword: headword, headword_folded: Nabu::Normalize.search_form(headword, language: language),
        gloss: gloss, body: "#{headword}: #{gloss}", content_sha256: "x", revision: 1, withdrawn: false
      )
    end

    # Scenario 43's shape on the MCP surface: LSJ leads, the overview names
    # every dictionary, Bailly's kings are marked names after its noun.
    def test_define_ranks_serves_an_overview_and_marks_names
      seed_shelf
      shelf_row("bailly", "μῆνις", entry_id: "μῆνις ²", gloss: "Mènis", language: "grc")
      shelf_row("bailly", "μῆνις", entry_id: "μῆνις:2", gloss: "colère durable, ressentiment", language: "grc")
      out = payload(call("nabu_define", { "lemma" => "μῆνις", "limit" => 1 }))
      assert_equal(["lsj"], out.fetch("entries").map { |e| e.fetch("dictionary") })
      assert_equal([%w[lsj wrath], ["bailly", "colère durable, ressentiment"]],
                   out.fetch("overview").map { |l| [l.fetch("dictionary"), l.fetch("gloss")] })
      assert_equal([1, 2], out.fetch("overview").map { |l| l.fetch("entries") })
      assert_equal 3, out.fetch("total")
      bailly = payload(call("nabu_define", { "lemma" => "μῆνις", "dictionary" => "bailly" })).fetch("entries")
      assert_equal([nil, true], bailly.map { |e| e["name"] })
    end

    # The grouped overview rides the record beside the old keys: your word,
    # its languages, the senses merged by their glosses with the headword
    # each row matched, and the count in plain words.
    def test_define_serves_the_grouped_overview_beside_the_old_keys
      seed_shelf
      shelf_row("bailly", "μῆνις", entry_id: "μῆνις:2", gloss: "colère durable, ressentiment", language: "grc")
      shelf_row("wiktionary-grc", "μῆνις", entry_id: "μῆνις:noun", gloss: "wrath", language: "grc")
      out = payload(call("nabu_define", { "lemma" => "μῆνις" }))
      %w[overview entries total note].each { |key| assert out.key?(key), "existing key #{key} kept" }
      refute out.key?("groups_more"), "no limit given: every row grouped"
      groups = out.fetch("groups")
      assert_equal 1, groups.size
      word = groups.first
      assert_equal "exact", word.fetch("match")
      refute word.key?("rule"), "your word needs no rule"
      language = word.fetch("languages").first
      assert_equal "grc", language.fetch("language")
      assert_equal false, language.fetch("look_alike")
      assert_equal 3, language.fetch("urns").size
      wrath = language.fetch("senses").find { |s| s.fetch("gloss") == "wrath" }
      assert_equal %w[lsj wiktionary-grc], wrath.fetch("dictionaries").sort
      assert_equal [{ "headword" => "μῆνις" }], wrath.fetch("headwords")
      assert_equal "3 entries in 3 dictionaries: your word μῆνις in grc (3 entries).", out.fetch("summary")
    end

    # A limit the caller gives bounds the groups as it bounds the entries:
    # the first rows in rank order, the rest counted in groups_more.
    def test_define_limit_bounds_the_groups_and_counts_the_rest
      seed_shelf
      shelf_row("bailly", "μῆνις", entry_id: "μῆνις:2", gloss: "colère durable, ressentiment", language: "grc")
      shelf_row("wiktionary-grc", "μῆνις", entry_id: "μῆνις:noun", gloss: "wrath", language: "grc")
      out = payload(call("nabu_define", { "lemma" => "μῆνις", "limit" => 1 }))
      urns = out.fetch("groups").flat_map { |w| w.fetch("languages") }.flat_map { |l| l.fetch("urns") }
      assert_equal [out.fetch("entries").first.fetch("urn")], urns, "the first row in rank order, as the entries"
      assert_equal 2, out.fetch("groups_more")
    end

    # No null gloss anywhere in the record: an overview row whose dictionary
    # holds no short gloss carries its leading entry's opening words,
    # flagged gloss_from: "entry"; an entry without one has no gloss key.
    def test_define_never_answers_a_null_gloss
      (1..2).each { |n| shelf_row("ducange", "AQUA", entry_id: "AQUA#{n}", gloss: nil, language: "lat") }
      shelf_row("lewis-short", "ăqua", entry_id: "n3259", gloss: "water", language: "lat")
      text = call("nabu_define", { "lemma" => "aqua", "lang" => "lat", "limit" => 10 })[:content][0][:text]
      refute_match(/"gloss"\s*:\s*(?:null|"\s*")/, text)
      out = JSON.parse(text)
      ducange = out.fetch("overview").find { |l| l.fetch("dictionary") == "ducange" }
      assert_equal "entry", ducange.fetch("gloss_from")
      # The fixture body is "AQUA: " — the headword alone, so the excerpt says the entry has no text.
      assert_equal "(the entry has no text)", ducange.fetch("gloss")
      lewis = out.fetch("overview").find { |l| l.fetch("dictionary") == "lewis-short" }
      refute lewis.key?("gloss_from"), "a dictionary's own gloss carries no flag"
      entries = out.fetch("entries").select { |e| e.fetch("dictionary") == "ducange" }
      refute_empty entries
      entries.each { |e| refute e.key?("gloss"), "an entry without a short gloss has no gloss key" }
    end

    # The dictionary argument takes the names readers use; an unknown one is
    # refused with its nearest names, not answered with an empty page.
    def test_define_dictionary_takes_reader_names_and_refuses_unknown_ones
      shelf_row("bailly", "μῆνις", entry_id: "μῆνις:2", gloss: "colère durable", language: "grc")
      out = payload(call("nabu_define", { "lemma" => "μῆνις", "dictionary" => "Bailly" }))
      assert_equal(["bailly"], out.fetch("entries").map { |e| e.fetch("dictionary") })
      error = assert_raises(Nabu::MCP::Tools::InvalidArguments) do
        call("nabu_define", { "lemma" => "μῆνις", "dictionary" => "baily" })
      end
      assert_match(/\Anabu_define: unknown dictionary "baily" — nearest: bailly/, error.message)
    end

    # Scenario 42's shape: Du Cange's seven homographs capped at three, the
    # note naming the cap; `dictionary` reads one whole.
    def test_define_caps_a_dictionarys_homographs_and_dictionary_lifts_it
      (1..7).each { |n| shelf_row("ducange", "AQUA", entry_id: "AQUA#{n}", gloss: "sense #{n}", language: "lat") }
      shelf_row("lewis-short", "ăqua", entry_id: "n3259", gloss: nil, language: "lat")
      out = payload(call("nabu_define", { "lemma" => "aqua", "lang" => "lat", "limit" => 10 }))
      assert_equal(%w[lewis-short ducange ducange ducange], out.fetch("entries").map do |e|
        e.fetch("dictionary")
      end)
      assert_match(/ducange \+4/, out.fetch("note"))
      whole = payload(call("nabu_define", { "lemma" => "aqua", "lang" => "lat", "limit" => 10,
                                            "dictionary" => "ducange" }))
      assert_equal 7, whole.fetch("entries").size
    end

    # Scenario 36's shape: Toller's supplement rides its main entry.
    def test_define_joins_a_supplement_to_its_main_entry
      shelf_row("bosworth-toller", "cyning", entry_id: "42433", gloss: "Add: , cynig (-eg)", language: "ang")
      shelf_row("bosworth-toller", "cyning", entry_id: "7147", gloss: "a king, ruler, emperor", language: "ang")
      entries = payload(call("nabu_define", { "lemma" => "cyning" })).fetch("entries")
      assert_equal(["a king, ruler, emperor"], entries.map { |e| e.fetch("gloss") })
      assert_equal(["urn:nabu:dict:bosworth-toller:42433"], entries.first.fetch("supplements").map do |s|
        s.fetch("urn")
      end)
    end

    def test_define_without_the_shelf_migration_degrades_gracefully
      bare = Nabu::Store.connect("sqlite::memory:")
      result = tools(catalog: bare, fulltext: @fulltext).call("nabu_define", { "lemma" => "μῆνις" })
      refute result[:isError]
      assert_match(/shelf|dictionar/i, text_of(result))
    ensure
      bare&.disconnect
    end

    # -- nabu_parallels (P15-1 intertext) -----------------------------------------

    PROEM = "ἄνδρα μοι ἔννεπε μοῦσα πολύτροπον ὃς μάλα πολλὰ"

    # An anchor, an OPEN quoter, and a RESEARCH_PRIVATE quoter of the same line —
    # so the default-exclusion and include_restricted contract can be probed.
    def seed_parallels
      anchor = make_document(urn: "urn:d:od", title: "Odyssey")
      make_passage(anchor, urn: "urn:d:od:1.1", text: PROEM, sequence: 0)
      openq = make_document(urn: "urn:d:pol", title: "Histories")
      make_passage(openq, urn: "urn:d:pol:1", text: "φησιν #{PROEM}", sequence: 0)
      secret = make_document(source: @private, urn: "urn:d:secret", title: "Private")
      make_passage(secret, urn: "urn:d:secret:1", text: "λέγει #{PROEM}", sequence: 0)
      rebuild!
    end

    def test_parallels_returns_hits_with_the_license_contract
      seed_parallels
      body = payload(call("nabu_parallels", { "urn" => "urn:d:od:1.1" }))
      assert_equal "parallels", body["type"]
      assert_equal "urn:d:od:1.1", body.dig("anchor", "urn")
      hit = body["hits"].find { |h| h["urn"] == "urn:d:pol:1" }
      refute_nil hit, "the open quoter is a hit"
      %w[urn language license_class source score shared_grams evidence].each do |field|
        assert hit.key?(field), "every hit carries #{field}"
      end
      assert_equal "open", hit["license_class"]
      assert(hit["evidence"].any? { |span| span.include?("ανδρα μοι εννεπε μουσα") }, "shared phrase evidence")
    end

    # The explain surface (present-only): each hit's per-gram rows, the
    # recorded row shape pinned, contributions summing to the score
    # decimal-exactly; off by default — the frozen hit shape unchanged.
    def test_parallels_explain_rides_each_hit_and_sums_to_its_score
      seed_parallels
      plain = payload(call("nabu_parallels", { "urn" => "urn:d:od:1.1" }))
      refute(plain["hits"].any? { |hit| hit.key?("explain") }, "no explain key unless asked")

      body = payload(call("nabu_parallels", { "urn" => "urn:d:od:1.1", "explain" => true }))
      hit = body["hits"].find { |h| h["urn"] == "urn:d:pol:1" }
      rows = hit.fetch("explain")
      assert_equal(%w[gram position positions df weight contribution status], rows.first.keys,
                   "the recorded row shape")
      assert_equal Rational(hit.fetch("score").to_s),
                   rows.sum { |row| Rational(row.fetch("contribution").to_s) },
                   "the rows decompose the served score exactly"
      assert_equal(hit.fetch("shared_grams"), rows.count { |row| row.fetch("status") == "shared" })
      assert(rows.reject { |row| row.fetch("status") == "shared" }.all? { |row| row.fetch("contribution").zero? })
    end

    def test_parallels_excludes_restricted_candidates_by_default
      seed_parallels
      urns = payload(call("nabu_parallels", { "urn" => "urn:d:od:1.1" }))["hits"].map { |h| h["urn"] }
      refute_includes urns, "urn:d:secret:1", "the research_private quoter is excluded by default"

      opened = payload(call("nabu_parallels", { "urn" => "urn:d:od:1.1", "include_restricted" => true }))
      assert_includes opened["hits"].map { |h| h["urn"] }, "urn:d:secret:1",
                      "include_restricted: true opts the private quoter back in"
    end

    def test_parallels_missing_urn_is_an_invalid_argument
      seed_parallels
      assert_raises(Nabu::MCP::Tools::InvalidArguments) { call("nabu_parallels", {}) }
    end

    # Copies of one passage (Query::PassageCopies) and the precedence rule
    # (Query::Precedence): the anchor's other edition stands under
    # anchor.also_held_in, never as a hit; a hit composed before the anchor
    # leads, flagged composed_earlier.
    def seed_copied_parallels
      perseus = make_document(urn: "urn:cts:greekLit:tlg0012.tlg002.perseus-grc2", title: "Odyssey")
      make_passage(perseus, urn: "#{perseus.urn}:1.1", text: PROEM, sequence: 0)
      cllg = make_document(urn: "urn:cts:greekLit:tlg0012.tlg002.cllg-grc1", title: "Odyssea")
      make_passage(cllg, urn: "#{cllg.urn}:1.1", text: PROEM, sequence: 0)
      later = make_document(urn: "urn:d:pol", title: "Histories")
      make_passage(later, urn: "urn:d:pol:1", text: "φησιν #{PROEM}", sequence: 0)
      earlier = make_document(urn: "urn:d:older", title: "Older")
      make_passage(earlier, urn: "urn:d:older:1", text: "ὡς #{PROEM} ἐκ", sequence: 0)
      { perseus => -800, later => -150, earlier => -900 }.each do |doc, year|
        @catalog[:document_axes].insert(document_id: doc.id, not_before: year, not_after: year, axis_source: "test",
                                        date_class: "composition")
      end
      Nabu::Store::WorkRegistry.rebuild!(catalog: @catalog,
                                         declared: Nabu::Store::WorkRegistry::Declared.new(holders: []))
      rebuild!
    end

    def test_parallels_fold_the_anchors_copies_and_lead_with_the_earlier_text
      seed_copied_parallels
      body = payload(call("nabu_parallels", { "urn" => "urn:cts:greekLit:tlg0012.tlg002.perseus-grc2:1.1" }))

      assert_equal ["urn:cts:greekLit:tlg0012.tlg002.cllg-grc1:1.1"], body.dig("anchor", "also_held_in")
      assert_equal(["urn:d:older:1", "urn:d:pol:1"], body["hits"].map { |hit| hit["urn"] })
      assert_equal([true, nil], body["hits"].map { |hit| hit["composed_earlier"] })
      assert_match(/composed before the anchor/, body["note"])
    end

    def test_search_leads_with_the_earliest_holder_of_the_phrase_and_folds_by_work
      seed_copied_parallels
      quote = make_document(urn: "urn:d:quote", title: "Quote")
      make_passage(quote, urn: "urn:d:quote:1", text: "ἄνδρα μοι", sequence: 0)
      @catalog[:document_axes].insert(document_id: quote.id, not_before: 200, not_after: 200, axis_source: "test",
                                      date_class: "composition")
      rebuild!
      body = payload(call("nabu_search", { "query" => "ἄνδρα μοι", "by_work" => true }))
      urns = body["matches"].map { |match| match["urn"] }

      assert_equal "urn:d:older:1", urns.first, "the earliest-composed holder of the phrase leads"
      assert_includes urns, "urn:d:quote:1"
      odyssey = body["matches"].find { |match| match["urn"].include?("tlg0012.tlg002") }
      assert_equal 1, odyssey.fetch("also_held_in").size, "the other Odyssey edition folds under the first"
      assert_match(/earliest-composed text holding these words/, body["note"])
      assert_match(/by_work: one hit per passage held/, body["note"])
    end

    # The live fault: "arma virumque cano" — the Aeneid's own line ranked
    # 44th, below the printed books quoting it, so the fetched page never
    # held it and the earliest-composed rule could not lead with it. A
    # dozen short quotations outrank the epic's long line here; the page
    # of one reads ten ranked hits.
    def seed_quoted_opening
      quotes = make_document(urn: "urn:d:florilegium", title: "Florilegium")
      12.times do |index|
        make_passage(quotes, urn: "urn:d:florilegium:#{index}", text: "«ἄνδρα μοι ἔννεπε»", sequence: index)
      end
      epic = make_document(urn: "urn:d:epic", title: "Odyssey")
      make_passage(epic, urn: "urn:d:epic:1.1", sequence: 0,
                         text: "#{PROEM} πλάγχθη ἐπεὶ Τροίης ἱερὸν πτολίεθρον ἔπερσε πολλῶν δ᾽ ἀνθρώπων")
      { quotes => 1500, epic => -700 }.each do |doc, year|
        @catalog[:document_axes].insert(document_id: doc.id, not_before: year, not_after: year, axis_source: "test",
                                        date_class: "composition")
      end
      rebuild!
    end

    def test_the_works_own_line_leads_from_below_the_fetched_page
      seed_quoted_opening
      body = payload(call("nabu_search", { "query" => '"ἄνδρα μοι ἔννεπε"', "limit" => 1 }))

      assert_equal "urn:d:epic:1.1", body["matches"].first["urn"],
                   "the earliest-composed holder leads though thirteen hits outrank it"
      assert_match(/earliest-composed text holding these words/, body["note"])
    end

    def test_a_restricted_holder_beyond_the_page_stays_out
      seed_quoted_opening
      @catalog[:documents].where(urn: "urn:d:epic").update(license_override: "research_private")
      body = payload(call("nabu_search", { "query" => '"ἄνδρα μοι ἔννεπε"', "limit" => 1 }))

      refute_equal "urn:d:epic:1.1", body["matches"].first["urn"], "the lookup admits what the page admits"
    end

    def test_a_quoted_phrase_search_leads_with_the_earliest_holder
      seed_copied_parallels
      body = payload(call("nabu_search", { "query" => '"ἄνδρα μοι"' }))

      assert_equal "urn:d:older:1", body["matches"].first["urn"],
                   "the quotation marks bind the words; the precedence rule still orders the page"
      assert_match(/earliest-composed text holding these words/, body["note"])
    end

    # Query::DeclaredTwins on the assistants' page: a document its record
    # declares the same text as a held one gives way where that one answers.
    def test_search_leaves_out_a_declared_twin_where_the_text_it_copies_answers
      held = make_document(urn: "urn:nabu:soas-tibetan:mila", title: "Mi la ras paḥi rnam thar")
      make_passage(held, urn: "#{held.urn}:74", text: "μῆνιν ἄειδε θεά", sequence: 0)
      twin = make_document(urn: "urn:nabu:classical-tibetan:mila", title: "The life of Milarepa")
      twin.update(metadata_json: JSON.generate("same_text" => held.urn))
      make_passage(twin, urn: "#{twin.urn}:047b:T26150", text: "μῆνιν ἄειδε θεά", sequence: 0)
      rebuild!
      body = payload(call("nabu_search", { "query" => "ἄειδε" }))

      assert_equal(["urn:nabu:soas-tibetan:mila:74"], body["matches"].map { |match| match["urn"] })
      assert_match(/1 hit of urn:nabu:classical-tibetan:mila left out: the same text as urn:nabu:soas-tibetan:mila/,
                   body["note"])
    end

    # Query::HeldTitles on the assistants' cards: a parallel-corpus pair
    # titled by file ids names the held Derge text of its Tōhoku side.
    def test_show_names_the_held_edition_of_a_parallel_corpus_side
      make_document(urn: "urn:nabu:derge-kangyur:toh12", title: "The Perfection of Wisdom in Eight Thousand Lines")
      pair = make_document(urn: "urn:nabu:mitra-parallel:SA_K05_bsu049_u:BO_K04_D0012:sa-bo",
                           title: "SA_K05_bsu049_u ∥ Tōhoku 12 — Sanskrit", language: "san")
      pair.update(metadata_json: JSON.generate("direction" => "sa-bo", "side" => "root",
                                               "parallel" => { "file" => "BO_K04_D0012",
                                                               "tohoku" => { "number" => "12" } },
                                               "root" => { "file" => "SA_K05_bsu049_u" }))
      make_passage(pair, urn: "#{pair.urn}:2", text: "evaṃ mayā śrutam /", sequence: 0, language: "san")
      body = payload(call("nabu_show", { "urn" => "#{pair.urn}:2" }))

      assert_equal "SA_K05_bsu049_u ∥ Tōhoku 12: The Perfection of Wisdom in Eight Thousand Lines — Sanskrit",
                   body["document_title"]
    end

    def test_search_refuses_by_work_outside_plain_text
      seed_corpus
      assert_raises(Nabu::MCP::Tools::InvalidArguments) do
        call("nabu_search", { "lemma" => "μῆνις", "by_work" => true })
      end
    end

    def test_parallels_unknown_urn_is_a_graceful_note
      seed_parallels
      result = call("nabu_parallels", { "urn" => "urn:d:nope:1" })
      refute result[:isError]
      assert_match(/not found/i, text_of(result))
    end

    def test_parallels_without_index_reports_rebuilding
      empty = Nabu::Store.connect_fulltext("sqlite::memory:")
      result = tools(fulltext: empty).call("nabu_parallels", { "urn" => "urn:d:od:1.1" })
      refute result[:isError]
      assert_match(/rebuilding/i, text_of(result))
    ensure
      empty&.disconnect
    end

    # -- nabu_links (P16-1 links journal) ------------------------------------------

    def seed_links_journal
      journal = Nabu::Store::LinksJournal.migrate!(Nabu::Store::LinksJournal.connect("sqlite::memory:"))
      run_id = Nabu::Store::LinksJournal.record_run!(
        journal, producer: "parallels", scope: "urn:d:od", params: { min_score: 0.05 },
                 code_version: "t/1"
      )
      Nabu::Store::LinksJournal.write_edge!(journal, from_urn: "urn:d:od:1.1", to_urn: "urn:d:pol:1",
                                                     kind: "parallel", score: 2.0, run_id: run_id)
      Nabu::Store::LinksJournal.write_edge!(journal, from_urn: "urn:d:od:1.1", to_urn: "urn:d:secret:1",
                                                     kind: "parallel", score: 1.0, run_id: run_id)
      journal
    end

    def test_links_returns_grouped_edges_with_resolution_and_run_provenance
      seed_parallels
      journal = seed_links_journal
      body = payload(tools(links: journal).call("nabu_links", { "urn" => "urn:d:od:1.1" }))
      assert_equal "links", body["type"]
      assert_equal "Odyssey", body["document"]
      edge = body.dig("kinds", "parallel").find { |e| e["urn"] == "urn:d:pol:1" }
      assert_equal %w[out Histories grc open],
                   [edge["direction"], edge["document"], edge["language"], edge["license_class"]]
      run = body["runs"].first
      assert_equal ["parallels", "urn:d:od", "t/1"], [run["producer"], run["scope"], run["code_version"]]
      assert_match(/PRESERVE license/, body["note"])
    ensure
      journal&.disconnect
    end

    # The envelope's source slug on every RESOLVED edge (passage or
    # document grain); an unresolved counterpart carries source null —
    # absence of a catalog row, said plainly.
    def test_links_edges_carry_the_counterpart_source_slug
      seed_parallels
      journal = seed_links_journal
      run_id = journal[:link_runs].get(:id)
      Nabu::Store::LinksJournal.write_edge!(journal, from_urn: "urn:d:od:1.1", to_urn: "urn:d:pol",
                                                     kind: "reference", score: nil, run_id: run_id)
      Nabu::Store::LinksJournal.write_edge!(journal, from_urn: "urn:d:od:1.1", to_urn: "urn:d:gone:1",
                                                     kind: "reference", score: nil, run_id: run_id)
      body = payload(tools(links: journal).call("nabu_links", { "urn" => "urn:d:od:1.1" }))
      parallel = body.dig("kinds", "parallel").find { |e| e["urn"] == "urn:d:pol:1" }
      assert_equal "perseus", parallel.fetch("source")
      references = body.dig("kinds", "reference").to_h { |e| [e.fetch("urn"), e.fetch("source")] }
      assert_equal({ "urn:d:pol" => "perseus", "urn:d:gone:1" => nil }, references)
    ensure
      journal&.disconnect
    end

    # An edge read through a declared id mapping (Nabu::LinkAliases) names
    # the held document and, ADDITIVELY, the journal's own uid and how it
    # maps; an edge read as written keeps exactly its old keys.
    def test_links_mapped_edges_carry_the_uid_they_were_read_from
      seed_parallels
      make_document(urn: "urn:nabu:derge-kangyur:toh337", title: "The Sūtra of the Wheel of Dharma")
      journal = seed_links_journal
      run_id = journal[:link_runs].get(:id)
      Nabu::Store::LinksJournal.write_edge!(journal, from_urn: "urn:d:od:1.1", to_urn: "urn:nabu:suttacentral:d337",
                                                     kind: "reference", score: nil, run_id: run_id)
      body = payload(tools(links: journal).call("nabu_links", { "urn" => "urn:d:od:1.1" }))
      edge = body.dig("kinds", "reference").first
      assert_equal ["urn:nabu:derge-kangyur:toh337", "urn:nabu:suttacentral:d337", "same"],
                   [edge["urn"], edge["via"], edge["relation"]]
      refute body.dig("kinds", "parallel").first.key?("via")
    ensure
      journal&.disconnect
    end

    def test_links_edge_detail_rides_the_payload
      seed_parallels
      journal = seed_links_journal
      run_id = Nabu::Store::LinksJournal.record_run!(
        journal, producer: "cognates", scope: "nt", params: { kind: "cognate" }, code_version: "t/1"
      )
      Nabu::Store::LinksJournal.write_edge!(
        journal, from_urn: "urn:d:od:1.1", to_urn: "urn:d:pol:1", kind: "cognate",
                 score: 1.0, detail: "MARK 1.1 · *bʰeh₂g- [ine-pro]", run_id: run_id
      )
      body = payload(tools(links: journal).call("nabu_links", { "urn" => "urn:d:od:1.1" }))
      cognate = body.dig("kinds", "cognate").first
      assert_equal "MARK 1.1 · *bʰeh₂g- [ine-pro]", cognate["detail"],
                   "the per-edge meet (P16-2) reaches MCP consumers"
      parallel = body.dig("kinds", "parallel").first
      assert_nil parallel["detail"]
    ensure
      journal&.disconnect
    end

    # The cost law's reader half: through the links union a mined-layer
    # edge (and its run) carries mined_at — ADDITIVE: a rebuild-lane edge's
    # payload keeps exactly its old keys.
    def test_links_mined_layer_edges_carry_their_mined_at
      seed_parallels
      Dir.mktmpdir("nabu-mcp-links") do |dir|
        journal = Nabu::Store::LinksJournal.open!(File.join(dir, "links.sqlite3"))
        run = Nabu::Store::LinksJournal.record_run!(journal, producer: "formulas", scope: "urn:d:od", params: {},
                                                             code_version: "f/1")
        Nabu::Store::LinksJournal.write_edge!(journal, from_urn: "urn:d:od:1.1", to_urn: "urn:d:pol:1", kind: "formula",
                                                       score: 1.0, detail: "g", run_id: run)
        journal.disconnect
        Nabu::Store::MinedLinks.mine!(File.join(dir, "mined.sqlite3"), producer: "parallels", scope: "urn:d:od",
                                                                       stamp: nil, inputs: nil, catalog: nil) do |db|
          mined = Nabu::Store::LinksJournal.record_run!(db, producer: "parallels", scope: "urn:d:od", params: {},
                                                            code_version: "p/2")
          Nabu::Store::LinksJournal.write_edge!(db, from_urn: "urn:d:od:1.1", to_urn: "urn:d:pol:1", kind: "parallel",
                                                    score: 2.0, run_id: mined)
          Nabu::Store::LinksJournal.finish_run!(db, mined)
        end
        union = Nabu::Store::LinkLayers.open_paths(links_path: File.join(dir, "links.sqlite3"),
                                                   mined_path: File.join(dir, "mined.sqlite3"))
        body = payload(tools(links: union).call("nabu_links", { "urn" => "urn:d:od:1.1" }))
        parallel = body.dig("kinds", "parallel").first
        assert_match(/\A\d{4}-\d\d-\d\d /, parallel.fetch("mined_at"))
        formula = body.dig("kinds", "formula").first
        assert_equal %w[detail direction document language license_class score source urn], formula.keys.sort,
                     "a rebuild-lane edge's payload is unchanged"
        mined_run = body["runs"].find { |row| row["producer"] == "parallels" }
        assert_equal(-1, mined_run["id"])
        assert mined_run.key?("mined_at")
        refute body["runs"].find { |row| row["producer"] == "formulas" }.key?("mined_at")
        assert_match(/mined layer/, body["note"])
        union.disconnect
      end
    end

    def test_links_excludes_restricted_counterparts_by_default
      seed_parallels
      journal = seed_links_journal
      urns = payload(tools(links: journal).call("nabu_links", { "urn" => "urn:d:od:1.1" }))
             .dig("kinds", "parallel").map { |e| e["urn"] }
      refute_includes urns, "urn:d:secret:1", "the research_private counterpart is excluded by default"

      opened = payload(tools(links: journal)
               .call("nabu_links", { "urn" => "urn:d:od:1.1", "include_restricted" => true }))
      assert_includes opened.dig("kinds", "parallel").map { |e| e["urn"] }, "urn:d:secret:1"
    ensure
      journal&.disconnect
    end

    def test_links_without_a_journal_is_a_graceful_note
      seed_parallels
      result = call("nabu_links", { "urn" => "urn:d:od:1.1" })
      refute result[:isError]
      assert_match(/no links journal.*batch producers/im, text_of(result))
      refute_match(/--batch/, text_of(result), "a reader of the tool cannot type a flag")
    end

    def test_links_unknown_urn_is_a_graceful_note_and_missing_urn_invalid
      seed_parallels
      journal = seed_links_journal
      result = tools(links: journal).call("nabu_links", { "urn" => "urn:d:nope:9" })
      refute result[:isError]
      assert_match(/not found/i, text_of(result))
      assert_raises(Nabu::MCP::Tools::InvalidArguments) { tools(links: journal).call("nabu_links", {}) }
    ensure
      journal&.disconnect
    end

    # -- nabu_etym (P14-1) --------------------------------------------------------

    # The shelf load is catalog-only and deterministic: replayed once per
    # class per starting state, restored from the snapshot after that
    # (StoreTestDB#class_template_step).
    def seed_recon_shelf(source: nil)
      class_template_step([:recon_shelf, source&.id], db: @catalog) do
        recon = source || Nabu::Store::Source.create(
          slug: "wiktionary-recon", name: "Wiktionary reconstructions",
          adapter_class: "Nabu::Adapters::WiktionaryRecon",
          license: "CC-BY-SA + GFDL", license_class: "attribution", enabled: true
        )
        Nabu::Store::DictionaryLoader.new(db: @catalog, source: recon)
                                     .load_from(Nabu::Adapters::WiktionaryRecon.new,
                                                workdir: Nabu::TestSupport.fixtures("wiktionary-recon"))
      end
    end

    def test_etym_walks_an_attested_lemma_with_counts_and_ancestors
      seed_recon_shelf
      doc = make_document(urn: "urn:nabu:test:chu", title: "Zographensis", language: "chu")
      make_passage(doc, urn: "urn:nabu:test:chu:1", text: "ба", sequence: 0, language: "chu",
                        lemmas: [%w[богъ ба]])
      rebuild!

      entries = payload(call("nabu_etym", { "lemma" => "богъ", "lang" => "chu" })).fetch("entries")
      assert_equal 1, entries.size
      entry = entries.first
      assert_equal "*bogъ", entry.fetch("headword")
      assert_equal "urn:nabu:dict:wiktionary-sla-pro:bogъ:noun:2", entry.fetch("urn")
      assert_equal "attribution", entry.fetch("license_class")
      assert_equal({ "language" => "chu", "word" => "богъ", "roman" => "bogŭ",
                     "borrowed" => false },
                   entry.fetch("matched_via"))
      cognate = entry.fetch("cognates").first
      assert_equal 1, cognate.fetch("attested_count"), "attested cognates sort first"
      assert_operator entry.fetch("cognates_total"), :>, entry.fetch("cognates").size,
                      "the cognate list is bounded with an honest total"
      assert_includes entry.fetch("ancestors").map { |a| a.fetch("headword") }, "*bʰeh₂g-",
                      "one proto-to-proto hop rides along"
    end

    # -- P26-0: the lemma tier mirrors the CLI labels ---------------------------
    # attested_count stays gold-only in every payload; silver rows ride as a
    # separate, labeled silver_count key — never summed, never a bare number.

    def seed_tiered_bog_corpus
      seed_recon_shelf
      gold_doc = make_document(urn: "urn:nabu:test:chu", title: "Zographensis", language: "chu")
      make_passage(gold_doc, urn: "urn:nabu:test:chu:1", text: "ба", sequence: 0, language: "chu",
                             lemmas: [%w[богъ ба]])
      silver_source = Nabu::Store::Source.create(
        slug: "auto", name: "Auto", adapter_class: "TestAdapter", license_class: "open", enabled: true
      )
      silver_doc = make_document(source: silver_source, urn: "urn:nabu:test:auto:chu",
                                 title: "Auto", language: "chu")
      2.times do |i|
        make_passage(silver_doc, urn: "urn:nabu:test:auto:chu:#{i + 1}", text: "богъ",
                                 sequence: i, language: "chu", lemmas: [%w[богъ богъ]])
      end
      silver_orv = make_document(source: silver_source, urn: "urn:nabu:test:auto:orv",
                                 title: "Auto orv", language: "orv")
      3.times do |i|
        make_passage(silver_orv, urn: "urn:nabu:test:auto:orv:#{i + 1}", text: "богъ",
                                 sequence: i, language: "orv", lemmas: [%w[богъ богъ]])
      end
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext,
                                    lemma_tiers: { "auto" => "silver" })
    end

    def test_etym_payload_serves_gold_attested_count_with_labeled_silver_beside_it
      seed_tiered_bog_corpus
      entries = payload(call("nabu_etym", { "lemma" => "богъ", "lang" => "chu" })).fetch("entries")
      cognates = entries.first.fetch("cognates")
      chu = cognates.find { |c| c["language"] == "chu" && c["word"] == "богъ" }
      assert_equal 1, chu.fetch("attested_count"), "gold-only, never gold+silver summed"
      assert_equal 2, chu.fetch("silver_count"), "the automatic count rides beside it, labeled"
      orv = cognates.find { |c| c["language"] == "orv" && c["word"] == "богъ" }
      assert_nil orv.fetch("attested_count"), "silver-only never claims gold attestation"
      assert_equal 3, orv.fetch("silver_count")
      bare = cognates.find { |c| c["attested_count"].nil? && !c.key?("silver_count") }
      refute_nil bare, "unattested cognates carry NO silver_count key — absence stays honest"
    end

    def test_search_lemma_payload_labels_silver_hits
      seed_tiered_bog_corpus
      matches = payload(call("nabu_search", { "lemma" => "богъ", "lang" => "chu" })).fetch("matches")
      gold_hit = matches.find { |m| m.fetch("urn") == "urn:nabu:test:chu:1" }
      silver_hit = matches.find { |m| m.fetch("urn") == "urn:nabu:test:auto:chu:1" }
      refute_nil gold_hit
      refute_nil silver_hit
      refute gold_hit.key?("tier"), "gold hits stay unlabeled (the CLI mirror)"
      assert_equal "silver", silver_hit.fetch("lemma_tier"), "silver hits say so"
      assert_equal "silver", silver_hit.fetch("tier"), "the old spelling stays for one release"
    end

    # -- P34-3: the equivalence tier in the payloads -------------------------
    # CEIPoM-shaped rows: Latin keys minted from scholar-curated
    # Classical-Latin equivalents on non-Latin passages, tier "equivalence".

    def seed_equivalence_corpus
      seed_recon_shelf
      equiv = Nabu::Store::Source.create(
        slug: "cle", name: "CLE", adapter_class: "TestAdapter", license_class: "attribution",
        enabled: true
      )
      doc = make_document(source: equiv, urn: "urn:nabu:test:cle:osc", title: "Tabula",
                          language: "osc")
      3.times do |i|
        make_passage(doc, urn: "urn:nabu:test:cle:osc:#{i + 1}", text: "deivai", sequence: i,
                          language: "osc",
                          tokens: [{ "lemma_id" => "1a", "latin_equivalent" => "deus",
                                     "form" => "deivai" }])
      end
      bog_id = @catalog[:dictionary_entries]
               .where(urn: "urn:nabu:dict:wiktionary-sla-pro:bogъ:noun:2").get(:id)
      @catalog[:dictionary_reflexes].insert(
        dictionary_entry_id: bog_id, seq: 99, lang_code: "lat", language: "lat",
        word: "deus", word_folded: "deus"
      )
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext,
                                    lemma_tiers: { "cle" => "equivalence" })
    end

    def test_search_lemma_payload_labels_equivalence_hits
      seed_equivalence_corpus
      matches = payload(call("nabu_search", { "lemma" => "deus" })).fetch("matches")
      hit = matches.find { |m| m.fetch("urn") == "urn:nabu:test:cle:osc:1" }
      refute_nil hit, "the Latin key must surface the Oscan passage"
      assert_equal "equivalence", hit.fetch("tier"),
                   "equivalence hits say so — never mistakable for attestation"
      assert_equal "osc", hit.fetch("language"), "the hit's language stays the passage's own"
    end

    def test_etym_payload_serves_equivalence_count_labeled_beside_nil_gold
      seed_equivalence_corpus
      entries = payload(call("nabu_etym", { "lemma" => "богъ", "lang" => "chu" })).fetch("entries")
      cognates = entries.first.fetch("cognates")
      lat = cognates.find { |c| c["language"] == "lat" && c["word"] == "deus" }
      refute_nil lat
      assert_nil lat.fetch("attested_count"),
                 "equivalence alone never claims gold attestation — the text is not Latin"
      assert_equal 3, lat.fetch("equivalence_count"),
                   "the scholar-curated count rides beside it, labeled"
      refute lat.key?("silver_count"), "equivalence is NOT silver — a different honesty"
    end

    # P26-4: concord is a formatter over LemmaSearch, so its rows mirror the
    # lemma-hit labels — tier key on non-gold rows only; gold and text-mode
    # rows carry no tier key at all.
    def test_concord_lemma_payload_labels_silver_rows
      seed_tiered_bog_corpus
      rows = payload(call("nabu_concord", { "lemma" => "богъ", "lang" => "chu" })).fetch("rows")
      gold_row = rows.find { |r| r.fetch("urn") == "urn:nabu:test:chu:1" }
      silver_row = rows.find { |r| r.fetch("urn") == "urn:nabu:test:auto:chu:1" }
      refute_nil gold_row
      refute_nil silver_row
      refute gold_row.key?("tier"), "gold rows stay unlabeled (the lemma-hit mirror)"
      assert_equal "silver", silver_row.fetch("lemma_tier"), "silver rows say so"
      assert_equal "silver", silver_row.fetch("tier"), "the old spelling stays for one release"
    end

    # P17-3: the payload nests the full shelf-visited chain and labels loan
    # edges — прьстъ → *pьrstъ → (nested) *pírštan → (nested) *per-, and
    # хлѣбъ's *hlaibaz ancestor carries edge_borrowed: true.
    def test_etym_payload_nests_the_multi_hop_chain_with_loan_edges
      seed_recon_shelf
      rebuild!
      entries = payload(call("nabu_etym", { "lemma" => "прьстъ" })).fetch("entries")
      pers = entries.find { |e| e.fetch("headword") == "*pьrstъ" } || flunk("*pьrstъ missing")
      pbs = pers.fetch("ancestors").find { |a| a.fetch("headword") == "*pírštan" } ||
            flunk("the PBS intermediate must nest")
      assert_includes pbs.fetch("ancestors").map { |a| a.fetch("headword") }, "*per-",
                      "the chain nests to the PIE root"

      bread = payload(call("nabu_etym", { "lemma" => "хлѣбъ" })).fetch("entries")
      xleb = bread.find { |e| e.fetch("headword") == "*xlěbъ" } || flunk("*xlěbъ missing")
      hlaibaz = xleb.fetch("ancestors").find { |a| a.fetch("headword") == "*hlaibaz" } ||
                flunk("*hlaibaz missing")
      assert_equal true, hlaibaz.fetch("edge_borrowed"), "the loan edge says so in the payload"
    end

    # The descent record beside the entries (the Descent screen's): the
    # walked line up to the root, each edge with the relation its source
    # states and that source; the loan of *hlaibaz into Proto-Slavic is a
    # borrowed edge, not an inherited one. Additive: entries keep their keys,
    # and gain their own stated etymology and the cognate rows' loan flag.
    def test_etym_carries_the_descent_tree_with_stated_relations
      seed_recon_shelf
      rebuild!
      body = payload(call("nabu_etym", { "lemma" => "хлѣбъ" }))
      tree = body.fetch("descent")
      nodes = tree.fetch("nodes").to_h { |n| [n.fetch("id"), n] }
      walked = tree.fetch("walked").map { |id| nodes.fetch(id).fetch("form") }
      assert_equal "хлѣбъ", walked.last
      assert_includes walked, "*hlaibaz"
      assert_equal tree.fetch("root"), tree.fetch("walked").first
      loan = tree.fetch("edges").find do |e|
        nodes[e["from"]]&.fetch("form") == "*hlaibaz" && nodes[e["to"]]&.fetch("form") == "*xlěbъ"
      end
      refute_nil loan
      assert_equal "borrowed", loan.fetch("relation")
      assert_equal "attribution", loan.dig("stated_by", "license_class")
      hlaibaz = body.fetch("entries").flat_map { |e| [e, *e.fetch("ancestors")] }
                                     .find { |e| e.fetch("headword") == "*hlaibaz" }
      assert(hlaibaz.fetch("cognates").any? { |c| c["borrowed"] == true }, "a marked loan row says so")
      suka = payload(call("nabu_etym", { "lemma" => "*suka" })).fetch("entries").first
      assert_equal %w[inherited ine-bsl-pro *śaukāˀ],
                   suka.fetch("etymons").first.values_at("relation", "language", "word")
    end

    def test_etym_needs_a_lemma
      assert_raises(Nabu::MCP::Tools::InvalidArguments) { call("nabu_etym", {}) }
    end

    def test_etym_no_match_words_the_absence
      seed_recon_shelf
      rebuild!
      result = call("nabu_etym", { "lemma" => "βλαβλα" })
      refute result[:isError]
      assert_empty payload(result).fetch("entries")
      note = payload(result).fetch("note")
      assert_match(/no reconstruction/i, note)
      assert_match(/'\*form'/, note, "the miss note must show the quoted-star syntax")
    end

    # -- P24-2: define/etym coordination ----------------------------------------

    # The starling shelves: piet/germet/baltet crosswalk WITH reflex rows,
    # vasmer prose-only (rus, zero reflex rows) — the incident fixture.
    def seed_starling_shelf
      source = Nabu::Store::Source.create(
        slug: "starling", name: "StarLing IE", adapter_class: "Nabu::Adapters::Starling",
        license: Nabu::Adapters::Starling::MANIFEST.license, license_class: "attribution"
      )
      Nabu::Store::DictionaryLoader.new(db: @catalog, source: source)
                                   .load_from(Nabu::Adapters::Starling.new,
                                              workdir: Nabu::TestSupport.fixtures("starling"))
    end

    # The owner incident (2026-07-16): a crosswalk miss where the
    # dictionary shelf holds the etymology (Vasmer сига́ть,) — nabu_etym
    # mirrors the CLI fallback: define_payload entries under
    # dictionary_entries + an explanatory note, entries honestly empty.
    def test_etym_crosswalk_miss_falls_back_to_define_payload_entries_with_a_note
      seed_starling_shelf
      result = payload(call("nabu_etym", { "lemma" => "сигать" }))
      assert_empty result.fetch("entries"), "no crosswalk path — no etym-shaped hits"
      entries = result.fetch("dictionary_entries")
      assert_equal(["urn:nabu:dict:starling-vasmer:12561"], entries.map { |e| e.fetch("urn") })
      assert_equal "сига́ть,", entries.first.fetch("headword"), "the define payload shape, verbatim"
      assert_match(/Near etymology:/, entries.first.fetch("body"))
      assert_match(/no reconstruction path in the crosswalk/, result.fetch("note"))
    end

    # The genuine total miss enumerates the crosswalk shelves DB-DRIVEN
    # (the P11 DEFINE_LANGS lesson): exactly the languages with reflex
    # rows, never the stale hardcoded proto roll call.
    def test_etym_total_miss_note_enumerates_the_live_crosswalk_shelves
      seed_starling_shelf
      result = payload(call("nabu_etym", { "lemma" => "зззз" }))
      assert_empty result.fetch("entries")
      refute result.key?("dictionary_entries"), "nothing anywhere — no fallback block"
      note = result.fetch("note")
      assert_match(/bat-pro, cau-lzg-pro, ccn-pro, ccs-pro, dra-pro, dra-sou-pro, dra-tkt-pro, gem-pro, /, note,
                   "derived from the live catalog (P104-3/P114: the new minting shelves joined)")
      assert_match(/qfa-chk-pro, qfa-yen-pro, sit-kir-pro, sit-pro, trk-pro, tuw-pro, xgn-pro\b/, note,
                   "tut-pro/qfa-cka-pro mint no reflex rows and must not appear; the P114 branch protos do")
      refute_match(%r{Proto-Slavic/PIE/Proto-Germanic}, note, "the hardcoded enumeration is gone")
      assert_match(/'\*form'/, note, "the quoting hint stays")
    end

    def test_etym_fallback_withholds_restricted_dictionary_entries
      source = Nabu::Store::Source.create(
        slug: "starling", name: "StarLing IE", adapter_class: "Nabu::Adapters::Starling",
        license: "grant", license_class: "research_private"
      )
      Nabu::Store::DictionaryLoader.new(db: @catalog, source: source)
                                   .load_from(Nabu::Adapters::Starling.new,
                                              workdir: Nabu::TestSupport.fixtures("starling"))
      result = payload(call("nabu_etym", { "lemma" => "сигать" }))
      refute result.key?("dictionary_entries"),
             "a restricted shelf must not leak through the fallback"
      revealed = payload(call("nabu_etym", { "lemma" => "сигать", "include_restricted" => true }))
      assert_equal(["urn:nabu:dict:starling-vasmer:12561"],
                   revealed.fetch("dictionary_entries").map { |e| e.fetch("urn") })
    end

    def test_etym_falls_back_to_a_bare_proto_headword_when_reflexes_miss
      seed_recon_shelf
      rebuild!
      # P14-10: nabu_etym shares Query::Etym's bare-form fallback — a proto
      # form typed directly (asterisk optional), ASCII-folded and
      # hyphen-tolerant, resolves to its reconstruction entry.
      entries = payload(call("nabu_etym", { "lemma" => "gwhew" })).fetch("entries")
      assert_equal 1, entries.size
      assert_equal "*gʷʰew-", entries.first.fetch("headword")
      refute entries.first.key?("matched_via"), "a direct headword hit, no reflex walk"
    end

    def test_etym_withholds_restricted_shelves_by_default
      restricted = Nabu::Store::Source.create(
        slug: "wiktionary-recon", name: "Wiktionary reconstructions",
        adapter_class: "Nabu::Adapters::WiktionaryRecon",
        license: "CC-BY-SA + GFDL", license_class: "research_private", enabled: true
      )
      seed_recon_shelf(source: restricted)
      rebuild!
      assert_empty payload(call("nabu_etym", { "lemma" => "*bogъ" })).fetch("entries")
      revealed = payload(call("nabu_etym", { "lemma" => "*bogъ", "include_restricted" => true }))
      refute_empty revealed.fetch("entries")
    end

    def test_etym_without_the_crosswalk_migration_degrades_gracefully
      bare = Nabu::Store.connect("sqlite::memory:")
      result = tools(catalog: bare, fulltext: @fulltext).call("nabu_etym", { "lemma" => "богъ" })
      refute result[:isError]
      assert_match(/reconstruction shelf/i, text_of(result))
    ensure
      bare&.disconnect
    end

    def test_define_carries_reflexes_on_reconstruction_entries
      seed_recon_shelf
      entries = payload(call("nabu_define", { "lemma" => "*bogъ", "lang" => "sla-pro" })).fetch("entries")
      refute_empty entries
      entry = entries.find { |e| e.fetch("urn").end_with?("bogъ:noun:2") }
      assert_equal "*bogъ", entry.fetch("headword")
      refute_empty entry.fetch("reflexes")
      assert_kind_of Integer, entry.fetch("reflexes_total")
    end

    # P18-3: the MCP payloads ride the DEDUPED ReflexViews (never raw
    # crosswalk rows) — a duplicate reflex row (multi-subtree descent, the
    # prīmus ×3 defect) appears once in both nabu_etym cognates and
    # nabu_define reflexes.
    def test_etym_and_define_payloads_ride_the_deduped_reflex_views
      seed_recon_shelf
      entry_row_id = @catalog[:dictionary_entries]
                     .where(urn: "urn:nabu:dict:wiktionary-sla-pro:bogъ:noun:2").get(:id)
      chu_row = @catalog[:dictionary_reflexes]
                .where(dictionary_entry_id: entry_row_id, language: "chu", word: "богъ").first
      dupe = chu_row.dup
      dupe.delete(:id)
      dupe[:seq] = 9_999
      @catalog[:dictionary_reflexes].insert(dupe)
      # Attest chu богъ so it sorts into the bounded cognate page.
      doc = make_document(urn: "urn:nabu:test:chu", title: "Zographensis", language: "chu")
      make_passage(doc, urn: "urn:nabu:test:chu:1", text: "ба", sequence: 0, language: "chu",
                        lemmas: [%w[богъ ба]])
      rebuild!

      etym_entries = payload(call("nabu_etym", { "lemma" => "*bogъ" })).fetch("entries")
      entry = etym_entries.find { |e| e.fetch("urn").end_with?("bogъ:noun:2") }
      chu = entry.fetch("cognates").select { |c| c["language"] == "chu" && c["word"] == "богъ" }
      assert_equal 1, chu.size, "nabu_etym serves the grouped view, one row per word"

      define_entries = payload(call("nabu_define", { "lemma" => "*bogъ", "lang" => "sla-pro" }))
                       .fetch("entries")
      reflexes = define_entries.find { |e| e.fetch("urn").end_with?("bogъ:noun:2") }
                               .fetch("reflexes")
                               .select { |c| c["language"] == "chu" && c["word"] == "богъ" }
      assert_equal 1, reflexes.size, "nabu_define serves the same grouped view"
    end

    def test_concord_with_a_missing_fts_table_degrades_gracefully
      seed_corpus
      @fulltext.drop_table(Nabu::Store::Indexer::TABLE)
      result = call("nabu_concord", { "query" => "μηνιν" })
      refute result[:isError], "a rebuild window is a state, not a fault"
      assert_match(/rebuilding.*retry shortly/i, text_of(result))
    end

    # -- degradation ---------------------------------------------------------------

    def test_search_with_a_missing_fts_table_degrades_to_a_retry_note
      seed_corpus
      @fulltext.drop_table(Nabu::Store::Indexer::TABLE) # mid-reindex window
      result = call("nabu_search", { "query" => "μηνιν" })
      refute result[:isError], "a rebuild window is a state, not a fault"
      assert_match(/rebuilding.*retry shortly/i, text_of(result))
    end

    def test_lemma_search_with_a_missing_lemma_table_degrades_gracefully
      seed_corpus
      @fulltext.drop_table(Nabu::Store::Indexer::LEMMA_TABLE)
      result = call("nabu_search", { "lemma" => "λέγω" })
      refute result[:isError]
      assert_match(/rebuilding|rebuild/i, text_of(result))
    end

    def test_missing_catalog_degrades_to_a_no_corpus_note
      absent = tools(catalog: nil, fulltext: nil)
      %w[nabu_search nabu_show nabu_concord nabu_status].each do |name|
        args = { "nabu_search" => { "query" => "x" }, "nabu_show" => { "urn" => "urn:x" },
                 "nabu_concord" => { "query" => "x" }, "nabu_status" => {} }.fetch(name)
        result = absent.call(name, args)
        refute result[:isError]
        assert_match(/no corpus.*sync.*rebuild/im, result[:content].fetch(0).fetch(:text))
      end
    end

    def test_sqlite_busy_is_retried_then_succeeds
      seed_corpus
      attempts = 0
      flaky_catalog = lambda do
        attempts += 1
        raise Sequel::DatabaseError, "SQLite3::BusyException: database is locked" if attempts == 1

        @catalog
      end
      result = tools(catalog: flaky_catalog, fulltext: @fulltext)
               .call("nabu_search", { "query" => "μηνιν" })
      refute result[:isError]
      assert_equal 1, payload(result).fetch("matches").size
    end

    def test_sqlite_busy_exhaustion_degrades_gracefully
      always_busy = -> { raise Sequel::DatabaseError, "database is locked (SQLITE_BUSY)" }
      result = tools(catalog: always_busy, fulltext: @fulltext)
               .call("nabu_status", {})
      refute result[:isError], "busy is a state, not a fault"
      assert_match(/busy.*retry/im, text_of(result))
    end

    # -- nabu_align (P11-3) ------------------------------------------------------

    ALIGN_REGISTRY_YAML = <<~YAML
      nt:
        title: "New Testament (parallel witnesses)"
        witnesses:
          - document: urn:nabu:proiel:greek-nt
          - document: urn:nabu:proiel:marianus
    YAML

    def align_registry(yaml = ALIGN_REGISTRY_YAML)
      Dir.mktmpdir do |dir|
        path = File.join(dir, "alignments.yml")
        File.write(path, yaml)
        return Nabu::AlignmentRegistry.load(path)
      end
    end

    # Two nc witnesses attesting MARK 2.3 (sentence-id urns, verse identity in
    # the token citation_parts — the live five-way shape, trimmed to two).
    def seed_aligned_corpus(source: nil)
      source ||= Nabu::Store::Source.create(
        slug: "proiel", name: "PROIEL", adapter_class: "TestAdapter",
        license_class: "nc", enabled: true
      )
      [["greek-nt", "grc", "καὶ ἔρχονται φέροντες πρὸς αὐτὸν παραλυτικὸν"],
       ["marianus", "chu", "Ꙇ придѫ къ немоу носѧште ослабленъ жилами"]].each do |tail, lang, text|
        doc = make_document(source: source, urn: "urn:nabu:proiel:#{tail}",
                            title: tail, language: lang)
        Nabu::Store::Passage.create(
          document_id: doc.id, urn: "#{doc.urn}:1", sequence: 0, language: lang,
          text: text, text_normalized: text, content_sha_raw: "x", revision: 1,
          annotations_json: JSON.generate(
            "tokens" => [{ "citation_part" => "MARK 2.3", "form" => "x" }]
          )
        )
      end
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext,
                                    alignments: align_registry)
    end

    def align_tools(registry = align_registry)
      Nabu::MCP::Tools.new(catalog: @catalog, fulltext: @fulltext, alignments: registry)
    end

    def test_align_renders_witnesses_with_the_full_license_contract
      seed_aligned_corpus
      result = align_tools.call("nabu_align", { "ref" => "mark 2:3" })

      refute result[:isError]
      body = payload(result)
      assert_equal "MARK 2.3", body.fetch("ref"), "the query ref is normalized"
      witnesses = body.fetch("witnesses")
      assert_equal(%w[greek-nt marianus], witnesses.map { |witness| witness.fetch("label") })
      witnesses.each do |witness|
        assert_equal "nc", witness.fetch("license_class")
        assert_equal "ok", witness.fetch("status")
        witness.fetch("sentences").each do |sentence|
          assert_match(/\Aurn:nabu:proiel:/, sentence.fetch("urn"))
          assert sentence.key?("language")
          assert_equal "nc", sentence.fetch("license_class")
          assert_equal "proiel", sentence.fetch("source")
        end
      end
      assert_match(/2 of 2/, body.fetch("note"))
    end

    PSALMS_REGISTRY_YAML = <<~YAML
      psalms:
        title: "Psalms"
        witnesses:
          - label: LXX
            extractor: cts-verse
            documents:
              PSA: urn:cts:greekLit:tlg0527.tlg027.1st1K-grc1
          - label: WEB (English)
            extractor: cts-verse
            numbering:
              system: "Hebrew (Masoretic)"
              ranges:
                - { from: 11, to: 113, shift: -1 }
            documents:
              PSA: urn:nabu:eng-web:psa
    YAML

    def test_align_surfaces_the_numbering_divergence_and_native_ref
      registry = align_registry(PSALMS_REGISTRY_YAML)
      source = Nabu::Store::Source.create(
        slug: "bible", name: "Bible", adapter_class: "TestAdapter", license_class: "attribution", enabled: true
      )
      [["urn:cts:greekLit:tlg0527.tlg027.1st1K-grc1", "grc", "22.1", "Κύριος ποιμαίνει με"],
       ["urn:nabu:eng-web:psa", "eng", "23.1", "Yahweh is my shepherd"]].each do |doc_urn, lang, tail, text|
        doc = make_document(source: source, urn: doc_urn, title: "Psalms", language: lang)
        Nabu::Store::Passage.create(
          document_id: doc.id, urn: "#{doc_urn}:#{tail}", sequence: 0, language: lang,
          text: text, text_normalized: text, content_sha_raw: "x", revision: 1, annotations_json: "{}"
        )
      end
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext, alignments: registry)

      body = payload(align_tools(registry).call("nabu_align", { "ref" => "PSA 22.1" }))
      lxx, web = body.fetch("witnesses")
      refute lxx.key?("numbering"), "the Greek witness is the work vocabulary — no numbering flag"
      assert_equal "Hebrew (Masoretic)", web.fetch("numbering"), "the WEB column is flagged as remapped"
      sentence = web.fetch("sentences").first
      assert_equal "urn:nabu:eng-web:psa:23.1", sentence.fetch("urn")
      assert_equal "PSA 23.1", sentence.fetch("native_ref"), "and reports its native Hebrew ref"
    end

    # The single-ref fold (mirrors `nabu align`'s compact render): witnesses
    # with nothing at the ref collapse into absent_witnesses + absent_counts;
    # long: true restores every witness column, misses and all.
    FOLD_REGISTRY_YAML = <<~YAML
      nt:
        title: "New Testament (parallel witnesses)"
        witnesses:
          - document: urn:nabu:proiel:greek-nt
          - document: urn:nabu:proiel:lacunose
          - document: urn:nabu:proiel:marianus
          - document: urn:nabu:proiel:ghost
    YAML

    def seed_fold_corpus
      seed_aligned_corpus
      source = Nabu::Store::Source.first(slug: "proiel")
      doc = make_document(source: source, urn: "urn:nabu:proiel:lacunose", title: "lacunose", language: "got")
      Nabu::Store::Passage.create(
        document_id: doc.id, urn: "#{doc.urn}:1", sequence: 0, language: "got",
        text: "jah qemun at imma", text_normalized: "jah qemun at imma", content_sha_raw: "x", revision: 1,
        annotations_json: JSON.generate("tokens" => [{ "citation_part" => "MARK 2.4", "form" => "x" }])
      )
      registry = align_registry(FOLD_REGISTRY_YAML)
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext, alignments: registry)
      registry
    end

    def test_align_single_ref_folds_absent_witnesses_by_default
      registry = seed_fold_corpus
      body = payload(align_tools(registry).call("nabu_align", { "ref" => "MARK 2.3" }))

      assert_equal(%w[greek-nt marianus], body.fetch("witnesses").map { |witness| witness.fetch("label") },
                   "only attesting witnesses keep their full blocks")
      assert_equal([{ "label" => "lacunose", "reason" => "not_attested" },
                    { "label" => "ghost", "reason" => "not_synced" }],
                   body.fetch("absent_witnesses"))
      assert_equal({ "not_attested" => 1, "not_synced" => 1, "total" => 2 }, body.fetch("absent_counts"))
      assert_match(/2 of 4/, body.fetch("note"), "the attestation count still names every witness")
      assert_match(/absent_witnesses/, body.fetch("note"))
      assert_match(/long/, body.fetch("note"), "the note names the opt-out")
    end

    def test_align_single_ref_long_restores_every_witness_column
      registry = seed_fold_corpus
      body = payload(align_tools(registry).call("nabu_align", { "ref" => "MARK 2.3", "long" => true }))

      assert_equal(%w[greek-nt lacunose marianus ghost],
                   body.fetch("witnesses").map { |witness| witness.fetch("label") })
      assert_equal(%w[ok no_match ok not_synced], body.fetch("witnesses").map { |witness| witness.fetch("status") })
      assert_empty body.fetch("absent_witnesses"), "nothing is folded under long"
      assert_equal({ "not_attested" => 0, "not_synced" => 0, "total" => 0 }, body.fetch("absent_counts"))
    end

    # The full library's nt hub registers ~375 witnesses, most absent at any
    # verse: absent_witnesses names only the first few, absent_counts counts
    # them all, and the note says how to see every one.
    def crowded_registry
      ghosts = (1..15).map { |n| "      - document: urn:nabu:proiel:ghost#{n}" }.join("\n")
      registry = align_registry("nt:\n  witnesses:\n      - document: urn:nabu:proiel:greek-nt\n#{ghosts}\n")
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext, alignments: registry)
      registry
    end

    def test_align_single_ref_caps_a_long_absent_list
      seed_aligned_corpus
      registry = crowded_registry
      body = payload(align_tools(registry).call("nabu_align", { "ref" => "MARK 2.3" }))
      cap = Nabu::Query::Align::ABSENT_NAMED

      assert_equal((1..cap).map { |n| "ghost#{n}" }, body.fetch("absent_witnesses").map { |row| row.fetch("label") })
      assert_equal({ "not_attested" => 0, "not_synced" => 15, "total" => 15 }, body.fetch("absent_counts"))
      assert body.fetch("absent_truncated")
      assert_match(/first #{cap} of 15/, body.fetch("note"))
      assert_match(/long: true/, body.fetch("note"))
    end

    def test_align_single_ref_long_lists_every_crowded_witness
      seed_aligned_corpus
      registry = crowded_registry
      body = payload(align_tools(registry).call("nabu_align", { "ref" => "MARK 2.3", "long" => true }))

      assert_equal 16, body.fetch("witnesses").size
      refute body.fetch("absent_truncated")
    end

    def test_align_schema_declares_long_as_an_optional_boolean
      schema = Nabu::MCP::Tools::ALIGN_SCHEMA
      assert_equal({ type: "boolean", default: false }, schema.dig(:properties, :long).slice(:type, :default))
      refute_includes Array(schema[:required]), "long"
    end

    def test_align_missing_ref_is_invalid_arguments
      assert_raises(Nabu::MCP::Tools::InvalidArguments) { align_tools.call("nabu_align", {}) }
    end

    def test_align_without_a_registry_notes_how_to_register
      seed_aligned_corpus
      result = tools.call("nabu_align", { "ref" => "MARK 2.3" })
      refute result[:isError], "an unconfigured hub is a state, not a fault"
      assert_match(/no alignment works registered/i, text_of(result))
    end

    def test_align_with_a_missing_index_table_degrades_gracefully
      seed_aligned_corpus
      @fulltext.drop_table?(Nabu::Store::AlignmentIndexer::TABLE)
      result = align_tools.call("nabu_align", { "ref" => "MARK 2.3" })
      refute result[:isError]
      assert_match(/alignment index/i, text_of(result))
    end

    def test_align_unknown_work_is_a_tool_error
      seed_aligned_corpus
      result = align_tools.call("nabu_align", { "ref" => "MARK 2.3", "work" => "iliad" })
      assert result[:isError], "a bad work id is caller-fixable — isError so the model corrects"
      assert_match(/iliad/, text_of(result))
    end

    def test_align_withholds_restricted_witnesses_by_default
      seed_aligned_corpus(source: @private)
      result = align_tools.call("nabu_align", { "ref" => "MARK 2.3" })

      refute result[:isError]
      body = payload(result)
      body.fetch("witnesses").each do |witness|
        assert_equal "withheld", witness.fetch("status")
        assert_empty witness.fetch("sentences")
      end
      refute_match(/παραλυτικὸν/, text_of(result), "restricted text must not leak")

      opted = payload(align_tools.call("nabu_align", { "ref" => "MARK 2.3",
                                                       "include_restricted" => true }))
      assert_equal(%w[ok ok], opted.fetch("witnesses").map { |witness| witness.fetch("status") })
    end

    def test_align_missing_catalog_degrades_to_no_corpus
      result = Nabu::MCP::Tools.new(catalog: nil, fulltext: @fulltext, alignments: align_registry)
                               .call("nabu_align", { "ref" => "MARK 2.3" })
      refute result[:isError]
      assert_match(/no corpus/i, text_of(result))
    end

    # -- nabu_align collate (P15-4) ---------------------------------------------

    COLLATE_REGISTRY_YAML = <<~YAML
      nt:
        title: "New Testament (parallel witnesses)"
        witnesses:
          - { document: urn:nabu:proiel:marianus, label: marianus }
          - { document: urn:nabu:ccmh:assemanianus, label: ccmh-assemanianus }
          - { document: urn:nabu:ccmh:marianus, label: ccmh-marianus }
    YAML

    # A chu corpus with the Cyrillic PROIEL Marianus + two Helsinki-ASCII CCMH
    # codices, so a chu/Latin cell collates and the Cyrillic witness is aside.
    def seed_collation_corpus(source: nil)
      source ||= Nabu::Store::Source.create(
        slug: "proiel", name: "PROIEL", adapter_class: "TestAdapter", license_class: "nc", enabled: true
      )
      [["urn:nabu:proiel:marianus", "Ꙇ придѫ къ немоу носѧште ослабленъ жилами", source],
       ["urn:nabu:ccmh:assemanianus", "*/i pridO k$ nemu nosEqe /oslablena ZIlamI", @open],
       ["urn:nabu:ccmh:marianus", "*J pridO k& nemu nosESte oslablen& Zilami", @open]].each do |urn, text, src|
        doc = make_document(source: src, urn: urn, title: urn.split(":").last, language: "chu")
        make_passage(doc, urn: "#{doc.urn}:1", text: text, sequence: 0, language: "chu",
                          tokens: [{ "citation_part" => "MARK 2.3", "form" => "x" }])
      end
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext,
                                    alignments: align_registry(COLLATE_REGISTRY_YAML))
    end

    def test_collate_returns_an_apparatus_with_a_cross_script_aside
      seed_collation_corpus
      body = payload(align_tools(align_registry(COLLATE_REGISTRY_YAML))
                     .call("nabu_align", { "ref" => "MARK 2.3", "collate" => true }))

      assert_equal "collation", body.fetch("type")
      ref = body.fetch("refs").first
      cell = ref.fetch("cells").find { |candidate| candidate.fetch("script") == "Latin" }
      assert_equal "ccmh-assemanianus", cell.fetch("base"), "base is first in registry order"
      variant = cell.fetch("witnesses").find { |witness| witness.fetch("label") == "ccmh-marianus" }
      assert_equal false, variant.fetch("agrees")
      ops = variant.fetch("edits").map { |edit| edit.fetch("op") }
      assert_includes ops, "sub", "the real CCMH divergence is a substitution"

      aside = ref.fetch("asides").find { |candidate| candidate.fetch("label") == "marianus" }
      assert_equal "Cyrillic", aside.fetch("script")
      assert_equal "cross_script", aside.fetch("reason")
      assert_match(/придѫ/, aside.fetch("text"))
    end

    GREEK_COLLATE_YAML = <<~YAML
      nt:
        title: "New Testament (parallel witnesses)"
        witnesses:
          - { document: urn:nabu:proiel:greek-nt, label: greek-nt }
          - { document: urn:nabu:cntr:02, label: CNTR 02 }
    YAML

    # Real MARK 2.3: the accented PROIEL base and the unaccented CNTR
    # transcription of Codex Alexandrinus, which moves φέροντες.
    def seed_greek_collation
      source = Nabu::Store::Source.create(
        slug: "proiel", name: "PROIEL", adapter_class: "TestAdapter", license_class: "nc", enabled: true
      )
      [["urn:nabu:proiel:greek-nt", "καὶ ἔρχονται φέροντες πρὸς αὐτὸν παραλυτικὸν αἰρόμενον ὑπὸ τεσσάρων."],
       ["urn:nabu:cntr:02", "και ερχονται προσ αυτον παραλυτικον φεροντεσ αιρομενον υπο τεσσαρων"]].each do |urn, text|
        doc = make_document(source: urn.include?("cntr") ? @open : source, urn: urn, title: urn, language: "grc")
        make_passage(doc, urn: "#{doc.urn}:1", text: text, sequence: 0, language: "grc",
                          tokens: [{ "citation_part" => "MARK 2.3", "form" => "x" }])
      end
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext,
                                    alignments: align_registry(GREEK_COLLATE_YAML))
    end

    def test_collate_compares_after_the_fold_and_reports_a_move
      seed_greek_collation
      tools = align_tools(align_registry(GREEK_COLLATE_YAML))
      body = payload(tools.call("nabu_align", { "ref" => "MARK 2.3", "collate" => true,
                                                "include_restricted" => true }))
      cell = body.fetch("refs").first.fetch("cells").first
      assert_equal "folded", cell.fetch("comparison")
      witness = cell.fetch("witnesses").first
      assert_equal 1, witness.fetch("variants")
      assert_equal [{ "op" => "move", "base" => ["φέροντες"], "witness" => ["φεροντεσ"], "after" => "παραλυτικον" }],
                   witness.fetch("edits")
      refute witness.key?("orthography"), "spelling-only differences only on request"

      asked = payload(tools.call("nabu_align", { "ref" => "MARK 2.3", "collate" => true, "orthography" => true,
                                                 "include_restricted" => true }))
      orth = asked.fetch("refs").first.fetch("cells").first.fetch("witnesses").first.fetch("orthography")
      assert_equal({ "op" => "orth", "base" => %w[καὶ ἔρχονται], "witness" => %w[και ερχονται] }, orth.first)
    end

    def test_collate_withholds_restricted_witnesses_from_the_diff
      restricted = Nabu::Store::Source.create(
        slug: "closed", name: "Closed", adapter_class: "TestAdapter", license_class: "restricted", enabled: true
      )
      seed_collation_corpus(source: restricted) # the Cyrillic marianus is now restricted
      tools = align_tools(align_registry(COLLATE_REGISTRY_YAML))

      body = payload(tools.call("nabu_align", { "ref" => "MARK 2.3", "collate" => true }))
      refute_match(/придѫ/, text_of(tools.call("nabu_align", { "ref" => "MARK 2.3", "collate" => true })),
                   "restricted witness text must not leak into the apparatus")
      withheld = body.fetch("refs").first.fetch("missing").find { |missing| missing.fetch("label") == "marianus" }
      assert_equal "withheld", withheld.fetch("status")

      opted = payload(tools.call("nabu_align",
                                 { "ref" => "MARK 2.3", "collate" => true, "include_restricted" => true }))
      labels = opted.fetch("refs").first.fetch("asides").map { |aside| aside.fetch("label") }
      assert_includes labels, "marianus", "include_restricted brings the withheld witness back"
    end

    # -- nabu_align ranges / chapters (P11-8) -----------------------------------

    RANGE_REGISTRY_YAML = <<~YAML
      ot:
        witnesses:
          - label: full
            extractor: cts-verse
            documents:
              JON: urn:nabu:src-a:jon
          - label: partial
            extractor: cts-verse
            documents:
              JON: urn:nabu:src-b:jon
    YAML

    def seed_range_corpus
      source = Nabu::Store::Source.create(
        slug: "bible", name: "Bible", adapter_class: "TestAdapter", license_class: "open", enabled: true
      )
      full = make_document(source: source, urn: "urn:nabu:src-a:jon", title: "Jonah", language: "grc")
      (1..10).each { |v| make_passage(full, urn: "#{full.urn}:1.#{v}", text: "greek verse #{v}", sequence: v - 1) }
      partial = make_document(source: source, urn: "urn:nabu:src-b:jon", title: "Jonas", language: "lat")
      make_passage(partial, urn: "#{partial.urn}:1.1", text: "latin one", sequence: 0)
      make_passage(partial, urn: "#{partial.urn}:1.3", text: "latin three", sequence: 1, language: "lat")
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext,
                                    alignments: align_registry(RANGE_REGISTRY_YAML))
    end

    def test_align_chapter_returns_a_refs_array_in_document_order
      seed_range_corpus
      body = payload(align_tools(align_registry(RANGE_REGISTRY_YAML)).call("nabu_align", { "ref" => "JON 1" }))

      assert_equal "alignment_range", body.fetch("type")
      assert_equal "JON 1", body.fetch("query")
      assert_equal 10, body.fetch("total_refs")
      assert_equal((1..10).map { |v| "JON 1.#{v}" }, body.fetch("refs").map { |r| r.fetch("ref") })
      first = body.fetch("refs").first.fetch("witnesses")
      assert_equal(%w[ok ok], first.map { |w| w.fetch("status") }, "verse 1 attested by both")
      second = body.fetch("refs")[1].fetch("witnesses")
      assert_equal(%w[ok no_match], second.map { |w| w.fetch("status") }, "verse 2 only in full")
    end

    def test_align_range_is_inclusive_and_carries_a_cap_accounting
      seed_range_corpus
      body = payload(align_tools(align_registry(RANGE_REGISTRY_YAML)).call("nabu_align", { "ref" => "JON 1.3-1.5" }))
      assert_equal((3..5).map { |v| "JON 1.#{v}" }, body.fetch("refs").map { |r| r.fetch("ref") })
      refute body.fetch("truncated")
      assert_equal 3, body.fetch("shown_refs")
    end

    def test_align_reversed_range_is_a_tool_error
      seed_range_corpus
      result = align_tools(align_registry(RANGE_REGISTRY_YAML)).call("nabu_align", { "ref" => "JON 1.5-1.3" })
      assert result[:isError]
      assert_match(/reversed range/, text_of(result))
    end

    # P11-9: a witness absent from every ref of a range is summarized once in
    # absent_witnesses and dropped from the per-ref witness columns.
    ABSENT_RANGE_REGISTRY_YAML = <<~YAML
      ot:
        witnesses:
          - label: full
            extractor: cts-verse
            documents:
              JON: urn:nabu:src-a:jon
          - label: partial
            extractor: cts-verse
            documents:
              JON: urn:nabu:src-b:jon
          - label: ghost
            extractor: cts-verse
            documents:
              JON: urn:nabu:src-z:jon
    YAML

    def test_align_range_lifts_all_absent_witnesses_out_of_the_per_ref_columns
      seed_range_corpus # seeds src-a + src-b; src-z (ghost) is never synced
      registry = align_registry(ABSENT_RANGE_REGISTRY_YAML)
      # Re-index so the registry the tools use matches the seeded index.
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext, alignments: registry)
      body = payload(align_tools(registry).call("nabu_align", { "ref" => "JON 1" }))

      assert_equal([{ "label" => "ghost", "reason" => "not_synced" }],
                   body.fetch("absent_witnesses"))
      body.fetch("refs").each do |group|
        labels = group.fetch("witnesses").map { |witness| witness.fetch("label") }
        assert_equal %w[full partial], labels, "the not_synced witness is gone from every ref"
      end
    end

    # -- nabu_cognates (P15-3) ----------------------------------------------------

    COGNATES_REGISTRY_YAML = <<~YAML
      nt:
        title: "New Testament (test witnesses)"
        witnesses:
          - document: urn:nabu:test:grc-nt
          - document: urn:nabu:test:marianus
          - document: urn:nabu:test:oe-mark
    YAML

    # The real recon shelf + three witnesses with gold lemmas in citation-
    # bearing tokens: MARK 1.1 meets grc ἔφᾰγον × chu богъ at PIE *bʰeh₂g-,
    # MARK 2.1 meets ang cāsere × chu цѣсар҄ь at gem-pro *kaisaraz (a loan).
    def seed_cognates_corpus(marianus_override: nil)
      class_template_step(:cognates_recon, db: @catalog) do
        recon = Nabu::Store::Source.create(
          slug: "wiktionary-recon", name: "Wiktionary reconstructions", license: "CC-BY-SA + GFDL",
          adapter_class: "Nabu::Adapters::WiktionaryRecon", license_class: "attribution"
        )
        Nabu::Store::DictionaryLoader.new(db: @catalog, source: recon)
                                     .load_from(Nabu::Adapters::WiktionaryRecon.new,
                                                workdir: Nabu::TestSupport.fixtures("wiktionary-recon"))
      end
      nc = Nabu::Store::Source.create(
        slug: "proiel", name: "PROIEL", adapter_class: "TestAdapter",
        license_class: "nc", enabled: true
      )
      [["grc-nt", "grc", nil, [["MARK 1.1", "ἔφᾰγον", "ἔφαγεν"]]],
       ["marianus", "chu", marianus_override,
        [["MARK 1.1", "богъ", "ба"], ["MARK 2.1", "цѣсар҄ь", "цѣсар҄ь"]]],
       ["oe-mark", "ang", nil, [["MARK 2.1", "cāsere", "cāsere"]]]].each do |tail, lang, override, rows|
        doc = make_document(source: nc, urn: "urn:nabu:test:#{tail}", title: tail,
                            language: lang, license_override: override)
        rows.each_with_index do |(ref, lemma, form), seq|
          Nabu::Store::Passage.create(
            document_id: doc.id, urn: "#{doc.urn}:#{seq + 1}", sequence: seq, language: lang,
            text: form, text_normalized: form, content_sha_raw: "x", revision: 1,
            annotations_json: JSON.generate(
              "citation" => ref,
              "tokens" => [{ "citation_part" => ref, "lemma" => lemma, "form" => form }]
            )
          )
        end
      end
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext,
                                    alignments: cognates_registry)
    end

    def cognates_registry
      align_registry(COGNATES_REGISTRY_YAML)
    end

    def cognates_tools
      Nabu::MCP::Tools.new(catalog: @catalog, fulltext: @fulltext, alignments: cognates_registry)
    end

    def test_cognates_groups_carry_the_root_shelf_and_witness_licenses
      seed_cognates_corpus
      result = cognates_tools.call("nabu_cognates", { "target" => "MARK 1.1" })

      refute result[:isError]
      body = payload(result)
      assert_equal "nt", body.fetch("work")
      assert_equal 1, body.fetch("total")
      group = body.fetch("groups").first
      assert_equal "MARK 1.1", group.fetch("ref")
      root = group.fetch("root")
      assert_equal "*bʰeh₂g-", root.fetch("headword")
      assert_equal "ine-pro", root.fetch("shelf")
      assert_equal "attribution", root.fetch("license_class")
      assert_equal "CC-BY-SA + GFDL", root.fetch("license")
      witnesses = group.fetch("witnesses")
      assert_equal(%w[chu grc], witnesses.map { |witness| witness.fetch("language") })
      witnesses.each do |witness|
        # P17-3: the per-edge loan flag rides every witness word — both
        # *bʰeh₂g- descents parsed unflagged, an honest false (null would
        # mean "predates the flag reparse").
        assert_equal false, witness.fetch("borrowed")
        witness.fetch("documents").each do |doc|
          assert_equal "nc", doc.fetch("license_class")
          assert_equal "proiel", doc.fetch("source")
        end
      end
    end

    def test_cognates_notes_the_borrowing_caveat_and_is_bounded
      seed_cognates_corpus
      body = payload(cognates_tools.call("nabu_cognates", { "target" => "nt", "limit" => 1 }))

      assert_equal 2, body.fetch("total")
      assert_equal 1, body.fetch("groups").size
      assert_match(/showing 1/, body.fetch("note"))
      assert_match(/borrowing/, body.fetch("note"))
    end

    # P18-3: nabu_cognates rides the hash-keyed Query::Cognates join — a
    # forced duplicate closure row still yields one group with one witness
    # word per language in the payload.
    def test_cognates_payload_rides_the_deduped_join
      seed_cognates_corpus
      table = @fulltext[Nabu::Store::ReflexRootsIndexer::TABLE]
      row = table.where(language: "chu", lemma_folded: "bogъ", # P27-2 skeleton key
                        root_urn: "urn:nabu:dict:wiktionary-ine-pro:bʰeh₂g-:root").first
      refute_nil row, "the closure must hold the chu богъ → *bʰeh₂g- row"
      table.insert(row)

      body = payload(cognates_tools.call("nabu_cognates", { "target" => "MARK 1.1" }))
      assert_equal 1, body.fetch("total"), "one (verse, root) group, not one per closure row"
      witnesses = body.fetch("groups").first.fetch("witnesses")
      assert_equal(%w[chu grc], witnesses.map { |w| w.fetch("language") },
                   "one witness word per language, the duplicate row invisible")
    end

    def test_cognates_langs_restricts_the_pair
      seed_cognates_corpus
      body = payload(cognates_tools.call("nabu_cognates",
                                         { "target" => "nt", "langs" => %w[ang chu] }))
      assert_equal(["*kaisaraz"], body.fetch("groups").map { |g| g.fetch("root").fetch("headword") })
    end

    def test_cognates_withholds_restricted_witnesses_by_default
      seed_cognates_corpus(marianus_override: "research_private")
      body = payload(cognates_tools.call("nabu_cognates", { "target" => "nt" }))
      assert_equal 0, body.fetch("total"),
                   "every meet involves the now-private chu witness — nothing may leak"

      shown = payload(cognates_tools.call("nabu_cognates",
                                          { "target" => "nt", "include_restricted" => true }))
      assert_equal 2, shown.fetch("total")
    end

    def test_cognates_needs_a_target
      assert_raises(Nabu::MCP::Tools::InvalidArguments) do
        cognates_tools.call("nabu_cognates", {})
      end
    end

    def test_cognates_unattested_ref_is_a_tool_error
      seed_cognates_corpus
      result = cognates_tools.call("nabu_cognates", { "target" => "JOHN 99.1" })
      assert result[:isError]
      assert_match(/not attested/, text_of(result))
    end

    def test_cognates_without_a_registry_notes_how_to_register
      result = tools.call("nabu_cognates", { "target" => "nt" })
      refute result[:isError]
      assert_match(/alignments\.yml/, text_of(result))
    end

    def test_cognates_with_a_missing_roots_table_degrades_gracefully
      seed_cognates_corpus
      @fulltext.drop_table(Nabu::Store::ReflexRootsIndexer::TABLE)
      result = cognates_tools.call("nabu_cognates", { "target" => "MARK 1.1" })
      refute result[:isError], "a missing derived table is a state, not a fault"
      assert_match(/rebuild/, text_of(result))
    end

    # -- read-only enforcement ------------------------------------------------------

    def test_readonly_connection_refuses_writes
      Dir.mktmpdir do |dir|
        path = File.join(dir, "catalog.sqlite3")
        rw = Nabu::Store.connect(path)
        Nabu::Store.migrate!(rw)
        rw.disconnect

        ro = Nabu::Store.connect(path, readonly: true)
        error = assert_raises(Sequel::DatabaseError) do
          ro[:sources].insert(slug: "evil", name: "Evil", adapter_class: "X",
                              license_class: "open")
        end
        assert_match(/readonly|read.only/i, error.message)
        assert_equal [], ro[:sources].all, "reads still work"
      ensure
        ro&.disconnect
      end
    end

    def test_show_resolves_a_dictionary_entry_urn_to_the_define_payload
      dict_id = @catalog[:dictionaries].insert(source_id: @open.id, slug: "lsj",
                                               title: "LSJ", language: "grc")
      @catalog[:dictionary_entries].insert(
        dictionary_id: dict_id, urn: "urn:nabu:dict:lsj:n1", entry_id: "n1",
        key_raw: "μῆνις", headword: "μῆνις", headword_folded: "μηνις",
        gloss: "wrath", body: "μῆνις body", content_sha256: "x", revision: 1, withdrawn: false
      )
      urn = "urn:nabu:dict:lsj:n1"
      result = call("nabu_show", { "urn" => urn })
      body = payload(result)
      entry = body.key?("entries") ? body.fetch("entries").first : body
      assert_equal urn, entry.fetch("urn")
      assert entry.fetch("headword")
    end
  end
end
