# frozen_string_literal: true

require "test_helper"

module MCP
  # The record fields nabu_show carries beside the text — the facts the
  # command line's show card and `nabu cite` already print: the document's
  # author, the source's own licence wording, the upstream address with
  # its pins, and the other holdings of the same work. Every key is
  # present-only (absent facts leave the payload byte-identical), the
  # holdings list is bounded with an honest note, and a withheld document
  # answers with the withheld note and nothing of its record.
  class ToolsShowRecordTest < Minitest::Test
    include StoreTestDB

    GRC = "urn:cts:greekLit:tlg0012.tlg001.perseus-grc2"
    ENG = "urn:cts:greekLit:tlg0012.tlg001.perseus-eng4"
    CLLG = "urn:cts:greekLit:tlg0012.tlg001.cllg-grc1"

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      @ledger = ledger_test_db
      @perseus = source("perseus-greek", "attribution", license: "CC BY-SA 4.0",
                                                        upstream_url: "https://github.com/PerseusDL/canonical-greekLit")
      @cllg = source("cllg-freed", "open")
      @grc = document(@perseus, GRC, "Iliad", "grc", "μῆνιν ἄειδε θεὰ")
      @eng = document(@perseus, ENG, "Iliad", "eng", "Sing, O goddess")
      @thes = document(@cllg, CLLG, "Ilias", "grc", "Μῆνιν ἄειδε θεὰ")
      @catalog[:document_facets].insert(document_id: @grc.id, facet: "author", value: "Homer")
      @ledger[:pins].insert(source_slug: "perseus-greek", repo_url: "https://github.com/PerseusDL/canonical-greekLit",
                            last_sync_sha: "daa9bbe6fd77aaaabbbbcccc", fetched_at: "2026-12-12T00:00:00Z")
    end

    def teardown
      @fulltext.disconnect
    end

    def source(slug, license_class, license: nil, upstream_url: nil)
      Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: "TestAdapter", license_class: license_class,
                                 license: license, upstream_url: upstream_url, enabled: true)
    end

    def document(source, urn, title, language, line, license_override: nil)
      doc = Nabu::Store::Document.create(source_id: source.id, urn: urn, title: title, language: language,
                                         license_override: license_override, content_sha256: "x", revision: 1)
      [line, "second line"].each_with_index do |text, index|
        Nabu::Store::Passage.create(document_id: doc.id, urn: "#{urn}:1.#{index + 1}", sequence: index,
                                    language: language, text: text,
                                    text_normalized: Nabu::Normalize.search_form(text, language: language),
                                    annotations_json: "{}", content_sha_raw: "x", revision: 1)
      end
      doc
    end

    def registry!
      Nabu::Store::WorkRegistry.rebuild!(catalog: @catalog,
                                         declared: Nabu::Store::WorkRegistry::Declared.new(holders: []))
    end

    def show(urn, ledger: @ledger, **args)
      tools = Nabu::MCP::Tools.new(catalog: @catalog, fulltext: @fulltext, ledger: ledger)
      JSON.parse(tools.call("nabu_show", { "urn" => urn }.merge(args.transform_keys(&:to_s)))[:content][0][:text])
    end

    def test_a_passage_carries_author_licence_wording_upstream_and_the_works_other_holdings
      registry!
      body = show("#{GRC}:1.1")

      assert_equal "Homer", body.fetch("author")
      assert_equal "CC BY-SA 4.0", body.fetch("license")
      assert_equal "attribution", body.fetch("license_class"), "the class key is unchanged beside the wording"
      upstream = body.fetch("upstream")
      assert_equal "https://github.com/PerseusDL/canonical-greekLit", upstream.fetch("url")
      assert_equal [{ "repo_url" => "https://github.com/PerseusDL/canonical-greekLit",
                      "sha" => "daa9bbe6fd77aaaabbbbcccc", "retrieved" => "2026-12-12", "basis" => "fetched" }],
                   upstream.fetch("pins")
      work = body.fetch("works").fetch(0)
      assert_equal "cts:tlg0012.tlg001", work.fetch("key")
      assert_equal "edition", work.fetch("role")
      assert_equal 2, work.fetch("others_total")
      assert_equal([CLLG, ENG], work.fetch("others").map { |other| other.fetch("urn") })
      assert_equal({ "urn" => ENG, "title" => "Iliad", "language" => "eng", "source" => "perseus-greek",
                     "role" => "translation", "license_class" => "attribution" },
                   work.fetch("others").last)
      refute work.key?("note"), "an uncut list carries no truncation note"
    end

    def test_a_document_and_a_range_carry_the_same_record_fields
      registry!
      [GRC, "#{GRC}:1.1-1.2"].each do |urn|
        body = show(urn)
        assert_equal "Homer", body.fetch("author"), urn
        assert_equal "CC BY-SA 4.0", body.fetch("license"), urn
        assert_equal "https://github.com/PerseusDL/canonical-greekLit", body.dig("upstream", "url"), urn
        assert_equal 2, body.fetch("works").fetch(0).fetch("others_total"), urn
      end
    end

    def test_absent_facts_leave_their_keys_absent
      body = show("#{CLLG}:1.1", ledger: nil)
      %w[author license upstream works].each { |key| refute body.key?(key), "#{key} is present-only" }
    end

    def test_without_a_ledger_the_upstream_url_stands_alone
      body = show("#{GRC}:1.1", ledger: nil)
      assert_equal({ "url" => "https://github.com/PerseusDL/canonical-greekLit", "pins" => [] }, body.fetch("upstream"))
    end

    # The source's wording names the source's class; a document whose
    # class is overridden is not under that wording, so it is not claimed.
    def test_an_overridden_document_does_not_claim_the_sources_licence_wording
      document(@perseus, "urn:cts:greekLit:tlg9999.tlg001.perseus-grc1", "Other", "grc", "λόγος",
               license_override: "nc")
      body = show("urn:cts:greekLit:tlg9999.tlg001.perseus-grc1:1.1")
      assert_equal "nc", body.fetch("license_class")
      refute body.key?("license")
    end

    def test_the_other_holdings_are_capped_with_an_honest_note
      cap = Nabu::MCP::Tools::SHOW_WORK_HOLDINGS_CAP
      (cap + 2).times do |index|
        document(@cllg, "urn:cts:greekLit:tlg0012.tlg001.extra-grc#{index}", "Ilias", "grc", "μῆνιν")
      end
      registry!
      work = show("#{GRC}:1.1").fetch("works").fetch(0)
      assert_equal cap, work.fetch("others").size
      assert_equal cap + 4, work.fetch("others_total")
      assert_match(/showing #{cap} of #{cap + 4} other holdings/, work.fetch("note"))
    end

    def test_a_withheld_document_answers_the_withheld_note_and_no_record
      secret = source("adhoc", "research_private", license: "private", upstream_url: "https://example.invalid/x")
      document(secret, "urn:nabu:adhoc:notes", "Notes", "grc", "μυστικον")
      tools = Nabu::MCP::Tools.new(catalog: @catalog, fulltext: @fulltext, ledger: @ledger)
      text = tools.call("nabu_show", { "urn" => "urn:nabu:adhoc:notes:1.1" })[:content][0][:text]
      assert_match(/excludes by default/, text)
      refute_match(/example\.invalid|μυστικον/, text)
    end

    def test_search_hits_carry_the_author_when_the_document_names_one
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
      tools = Nabu::MCP::Tools.new(catalog: @catalog, fulltext: @fulltext)
      body = JSON.parse(tools.call("nabu_search", { "query" => "ἄειδε" })[:content][0][:text])
      by_urn = body.fetch("matches").to_h { |match| [match.fetch("urn"), match] }
      assert_equal "Homer", by_urn.fetch("#{GRC}:1.1").fetch("author")
      refute by_urn.fetch("#{CLLG}:1.1").key?("author"), "a document naming no author adds no key"
    end
  end
end
