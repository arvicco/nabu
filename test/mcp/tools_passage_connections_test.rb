# frozen_string_literal: true

require "test_helper"
require "json"

module MCP
  # What the read page's side panel of parallels and links reads, from the
  # assistants' own tools (one code path, every field additive):
  #
  # - nabu_links: each edge with the label fields (language by name,
  #   family, date, kind, place), the count of every kind before the
  #   per-kind bound, whether a link-mining run has covered the passage's
  #   source (`coverage`), and the dictionary entries whose citations point
  #   at the passage (`cited_by_dictionaries`, Query::CitedBy) —
  #   restricted shelves held out like every other surface;
  # - nabu_parallels: each hit and lemma echo with the label fields;
  # - nabu_show: another translator's edition named with its passage at the
  #   same citation where held, and every other holding of a work with its
  #   stated translator.
  class ToolsPassageConnectionsTest < Minitest::Test
    include StoreTestDB

    ILIAD = "urn:cts:greekLit:tlg0012.tlg001"
    GRC = "#{ILIAD}.perseus-grc2".freeze
    BUTLER = "#{ILIAD}.perseus-eng4".freeze
    MURRAY = "#{ILIAD}.perseus-eng3".freeze
    QUOTER = "urn:nabu:scholia:quote"
    PROEM = "μῆνιν ἄειδε θεὰ Πηληϊάδεω Ἀχιλῆος οὐλομένην"

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      @journal = Nabu::Store::LinksJournal.migrate!(Nabu::Store::LinksJournal.connect("sqlite::memory:"))
      @perseus = source("perseus-greek", "attribution")
      @scholia = source("scholia", "open")
      @lexica = source("lexica", "attribution")
      @private = source("private-lexica", "research_private")
      document(@perseus, GRC, "grc", [["1.1", PROEM], ["1.2", "ἣ μυρί᾽ Ἀχαιοῖς ἄλγε᾽ ἔθηκε"]])
      document(@perseus, BUTLER, "eng", [["1.1", "Sing, O goddess, the anger"]], translator: "Samuel Butler")
      document(@perseus, MURRAY, "eng", [["1.1", "The wrath sing, goddess"]], translator: "Augustus Taber Murray")
      document(@scholia, QUOTER, "grc", [["1", "ὁ ποιητής φησι #{PROEM}"]])
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
    end

    def teardown
      @fulltext.disconnect
      @journal.disconnect
    end

    def source(slug, license_class)
      Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: "TestAdapter", license_class: license_class,
                                 enabled: true)
    end

    def document(source, urn, language, passages, translator: nil)
      metadata = JSON.generate(translator ? { "translator" => translator } : {})
      row = Nabu::Store::Document.create(source_id: source.id, urn: urn, title: "Iliad", language: language,
                                         content_sha256: "x", revision: 1, metadata_json: metadata)
      passages.each_with_index do |(suffix, text), index|
        Nabu::Store::Passage.create(document_id: row.id, urn: "#{urn}:#{suffix}", sequence: index,
                                    language: language, text: text,
                                    text_normalized: Nabu::Normalize.search_form(text, language: language),
                                    annotations_json: "{}", content_sha_raw: "x", revision: 1)
      end
      row
    end

    def lects
      @lects ||= Nabu::Lects.load(Nabu::TestSupport.fixtures("nabu-lects"))
    end

    def call(name, args)
      tools = Nabu::MCP::Tools.new(catalog: @catalog, fulltext: @fulltext, links: @journal, lects: lects)
      text = tools.call(name, args)[:content][0][:text]
      JSON.parse(text)
    rescue JSON::ParserError
      text
    end

    def run!(producer, scope)
      Nabu::Store::LinksJournal.record_run!(@journal, producer: producer, scope: scope, params: {},
                                                      code_version: "t/1")
    end

    def edge!(from, to, kind, run_id)
      Nabu::Store::LinksJournal.write_edge!(@journal, from_urn: from, to_urn: to, kind: kind, score: 1.0,
                                                      run_id: run_id)
    end

    def dictionary(slug, title, source)
      @catalog[:dictionaries].insert(source_id: source.id, slug: slug, title: title, language: "grc")
    end

    def cite!(dictionary_id, headword, citation)
      id = @catalog[:dictionary_entries].insert(
        dictionary_id: dictionary_id, urn: "urn:nabu:dict:#{dictionary_id}:#{headword}", entry_id: headword,
        key_raw: headword, headword: headword, headword_folded: headword, gloss: "wrath", body: headword,
        content_sha256: "x"
      )
      @catalog[:dictionary_citations].insert(dictionary_entry_id: id, seq: 0, urn_raw: "#{ILIAD}:#{citation}",
                                             cts_work: ILIAD, citation: citation, label: "Il. #{citation}")
      "urn:nabu:dict:#{dictionary_id}:#{headword}"
    end

    # -- nabu_links ------------------------------------------------------------

    def test_links_edges_carry_their_labels_and_every_kind_its_count
      run_id = run!("references", "perseus-greek")
      edge!("#{GRC}:1.1", "#{QUOTER}:1", "reference", run_id)
      edge!("#{GRC}:1.1", "#{GRC}:1.2", "formula", run_id)

      body = call("nabu_links", { "urn" => "#{GRC}:1.1", "limit" => 1 })
      edge = body.dig("kinds", "reference", 0)
      assert_equal "#{QUOTER}:1", edge.fetch("urn")
      refute_nil edge["language_name"], "the edge names its language for the label strip"
      assert_equal({ "formula" => 1, "reference" => 1 }, body.fetch("counts"))
    end

    def test_links_say_a_run_has_covered_the_passages_source
      run!("references", "perseus-greek")

      coverage = call("nabu_links", { "urn" => "#{GRC}:1.1" }).fetch("coverage")
      assert_equal "perseus-greek", coverage.fetch("source")
      assert coverage.fetch("covered")
    end

    def test_links_say_no_run_has_covered_a_source_no_run_named
      run!("references", "perseus-greek")

      coverage = call("nabu_links", { "urn" => "#{QUOTER}:1" }).fetch("coverage")
      assert_equal ["scholia", false], coverage.values_at("source", "covered")
    end

    def test_a_run_scoped_to_the_document_covers_its_passages
      run!("parallels", QUOTER)

      assert call("nabu_links", { "urn" => "#{QUOTER}:1" }).dig("coverage", "covered")
    end

    def test_links_name_the_dictionary_entries_citing_the_passage_restricted_shelves_held_out
      wrath = cite!(dictionary("lsj", "A Greek-English Lexicon", @lexica), "μῆνις", "1.1")
      cite!(dictionary("private", "A Private Lexicon", @private), "μῆνις", "1.1")

      cited = call("nabu_links", { "urn" => "#{GRC}:1.1" }).fetch("cited_by_dictionaries")
      assert_equal 1, cited.fetch("total")
      entry = cited.fetch("entries").fetch(0)
      assert_equal [wrath, "μῆνις", "A Greek-English Lexicon", "Il. 1.1", "attribution"],
                   entry.values_at("urn", "headword", "dictionary_title", "label", "license_class")
      refute_nil entry["language_name"], "the entry names its language for the label strip"

      opened = call("nabu_links", { "urn" => "#{GRC}:1.1", "include_restricted" => true })
      assert_equal 2, opened.dig("cited_by_dictionaries", "total")
    end

    def test_a_passage_no_dictionary_cites_says_so_with_a_zero
      cited = call("nabu_links", { "urn" => "#{GRC}:1.2" }).fetch("cited_by_dictionaries")
      assert_equal [[], 0], cited.values_at("entries", "total")
    end

    # -- nabu_parallels ------------------------------------------------------------

    def test_parallels_hits_carry_their_labels
      body = call("nabu_parallels", { "urn" => "#{GRC}:1.1" })
      hit = body.fetch("hits").find { |h| h["urn"] == "#{QUOTER}:1" }
      refute_nil hit, "the quoting passage is a parallel"
      refute_nil hit["language_name"], "the hit names its language for the label strip"
    end

    # -- nabu_show: the other translators ---------------------------------------------

    def test_another_translators_edition_names_its_passage_at_the_same_citation
      body = call("nabu_show", { "urn" => "#{GRC}:1.1", "parallel" => true })
      other = body.fetch("other_counterparts").find { |entry| entry["urn"] == MURRAY }
      refute_nil other, "Murray's translation is named beside Butler's"
      assert_equal "#{MURRAY}:1.1", other.fetch("passage")
    end

    def test_every_other_holding_of_a_work_names_its_translator
      Nabu::Store::WorkRegistry.rebuild!(catalog: @catalog,
                                         declared: Nabu::Store::WorkRegistry::Declared.new(holders: []))

      others = call("nabu_show", { "urn" => "#{BUTLER}:1.1" }).fetch("works").fetch(0).fetch("others")
      murray = others.find { |other| other["urn"] == MURRAY }
      refute_nil murray, "Murray's translation is another holding of the work"
      assert_equal "Augustus Taber Murray", murray.fetch("translator")
      greek = others.find { |other| other["urn"] == GRC }
      refute greek.key?("translator"), "a holding that states no translator carries no key"
    end
  end
end
