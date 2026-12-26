# frozen_string_literal: true

require "test_helper"
require "json"
require "open3"
require "tmpdir"

module UI
  # The Dictionary screen's entry card shows the passages the library holds
  # for an entry sense by sense: app.js is run under a minimal stand-in for
  # the browser's document (test/ui/entry_senses_harness.js) and draws the
  # LSJ λόγος card from the REAL define answer — each numbered sense that
  # holds a passage (or heads one) in the dictionary's order, indented by
  # depth, its held passages as links into Read.
  class EntrySensesTest < Minitest::Test
    include StoreTestDB

    HARNESS = File.expand_path("entry_senses_harness.js", __dir__)
    APP_JS = File.join(Nabu::UI::App::PUBLIC_DIR, "app.js")
    HDT = "urn:cts:greekLit:tlg0016.tlg001.perseus-grc2"
    ILIAD = "urn:cts:greekLit:tlg0012.tlg001.perseus-grc2"

    def setup
      @catalog = store_test_db
      lexica = Nabu::Store::Source.create(slug: "lexica", name: "Perseus Lexica", adapter_class: "Nabu::Adapters::Lexica",
                                          license: "CC BY-SA 4.0", license_class: "attribution", enabled: true)
      Nabu::Store::DictionaryLoader.new(db: @catalog, source: lexica)
                                   .load_from(Nabu::Adapters::Lexica.new, workdir: Nabu::TestSupport.fixtures("lexica"))
      texts = Nabu::Store::Source.create(slug: "perseus", name: "Perseus", adapter_class: "TestAdapter",
                                         license_class: "attribution", enabled: true)
      { HDT => "3.142", ILIAD => "15.393" }.each do |urn, citation|
        doc = Nabu::Store::Document.create(source_id: texts.id, urn: urn, title: urn, language: "grc",
                                           content_sha256: "x", revision: 1)
        Nabu::Store::Passage.create(document_id: doc.id, urn: "#{urn}:#{citation}", sequence: 1, language: "grc",
                                    text: "λόγος", text_normalized: "λογοσ", content_sha_raw: "x", revision: 1)
      end
    end

    def entry
      tools = Nabu::MCP::Tools.new(catalog: @catalog, fulltext: nil, lects: nil)
      answer = JSON.parse(tools.call("nabu_define", { "lemma" => "λόγος", "lang" => "grc" })[:content][0][:text])
      answer.fetch("entries").find { |e| e.fetch("dictionary") == "lsj" }
    end

    def rendered(answer)
      Dir.mktmpdir("nabu-senses") do |dir|
        path = File.join(dir, "entry.json")
        File.write(path, JSON.generate(answer))
        out, err, status = Open3.capture3("node", HARNESS, APP_JS, path)
        assert status.success?, "the harness ran app.js: #{err}"
        JSON.parse(out)
      end
    end

    def test_the_entry_card_shows_held_passages_under_their_own_sense
      rows = rendered(entry).fetch("rows")
      assert_equal(["I. computation, reckoning", "1. account of money handled", "VI. verbal expression or utterance",
                    "a. pl., without Art., talk"], rows.map { |row| row.fetch("text") })
      assert_equal(%w[0 1 0 1], rows.map { |row| row.fetch("depth") })
      assert_equal [{ "href" => "#read?urn=#{CGI.escape("#{HDT}:3.142")}", "text" => "Hdt. 3.142" }],
                   rows[1].fetch("links")
      assert_equal "Il. 15.393", rows[3].fetch("links").first.fetch("text")
      assert_empty rows[0].fetch("links"), "a numeral heading its sub-senses carries no passage of its own"
    end

    def test_an_entry_without_senses_draws_no_sense_block
      plain = entry.except("senses")
      refute rendered(plain).fetch("tree")
    end
  end
end
