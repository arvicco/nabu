# frozen_string_literal: true

require "test_helper"
require "json"
require "open3"
require "tmpdir"

module UI
  # The Dictionary screen's entry card draws the entry's attestations sense
  # by sense from the record an entry opened by its address carries
  # (nabu_show's `attestations`, the define tool's `attest`): each sense
  # with its counts and its earliest dated passage, the passages as links
  # into Read with their dates and snippets. app.js runs under the minimal
  # document stand-in of test/ui/entry_senses_harness.js.
  class EntryAttestationsTest < Minitest::Test
    include StoreTestDB

    HARNESS = File.expand_path("entry_senses_harness.js", __dir__)
    APP_JS = File.join(Nabu::UI::App::PUBLIC_DIR, "app.js")
    HDT = "urn:cts:greekLit:tlg0016.tlg001.perseus-grc2"

    def setup
      @catalog = store_test_db
      lexica = Nabu::Store::Source.create(slug: "lexica", name: "Perseus Lexica", adapter_class: "Nabu::Adapters::Lexica",
                                          license: "CC BY-SA 4.0", license_class: "attribution", enabled: true)
      Nabu::Store::DictionaryLoader.new(db: @catalog, source: lexica)
                                   .load_from(Nabu::Adapters::Lexica.new, workdir: Nabu::TestSupport.fixtures("lexica"))
      texts = Nabu::Store::Source.create(slug: "perseus", name: "Perseus", adapter_class: "TestAdapter",
                                         license_class: "attribution", enabled: true)
      doc = Nabu::Store::Document.create(source_id: texts.id, urn: HDT, title: "Histories", language: "grc",
                                         content_sha256: "x", revision: 1)
      @catalog[:document_axes].insert(document_id: doc.id, not_before: -430, not_after: -430,
                                      date_class: "composition", axis_source: "test")
      Nabu::Store::Passage.create(document_id: doc.id, urn: "#{HDT}:3.142", sequence: 1, language: "grc",
                                  text: "τῶν χρημάτων λόγον ὑμῖν δώσω", text_normalized: "x", content_sha_raw: "x",
                                  revision: 1)
    end

    def entry
      tools = Nabu::MCP::Tools.new(catalog: @catalog, fulltext: nil, lects: nil)
      JSON.parse(tools.call("nabu_show", { "urn" => "urn:nabu:dict:lsj:n63772" })[:content][0][:text])
    end

    def rendered(answer)
      Dir.mktmpdir("nabu-attest") do |dir|
        path = File.join(dir, "entry.json")
        File.write(path, JSON.generate(answer))
        out, err, status = Open3.capture3("node", HARNESS, APP_JS, path)
        assert status.success?, "the harness ran app.js: #{err}"
        JSON.parse(out)
      end
    end

    def test_each_sense_shows_its_counts_its_earliest_and_its_passages
      rows = rendered(entry).fetch("rows")
      money = rows.find { |row| row.fetch("text").start_with?("1. account of money handled") }
      assert_equal "1. account of money handled — 9 citations, 1 in the library; earliest Hdt. 3.142 (430 BCE)",
                   money.fetch("text")
      assert_equal "1", money.fetch("depth")
      assert_equal [{ "href" => "#read?urn=#{CGI.escape("#{HDT}:3.142")}", "text" => "Hdt. 3.142" }],
                   money.fetch("links")
      heading = rows.find { |row| row.fetch("text") == "I. computation, reckoning" }
      assert heading, "a numeral with no citation of its own heads its sub-senses"
      fable = rows.find { |row| row.fetch("text").start_with?("1. fable") }
      assert_match(/— \d+ citations, none in the library\z/, fable.fetch("text"))
    end

    def test_an_entry_card_without_attestations_keeps_the_held_senses_block
      plain = entry.except("attestations")
      rows = rendered(plain).fetch("rows")
      assert_equal "I. computation, reckoning", rows.first.fetch("text")
      assert_equal "1. account of money handled", rows[1].fetch("text")
    end
  end
end
