# frozen_string_literal: true

require "test_helper"

module MCP
  # "Translation beside it" on the read page: the tool record a passage
  # carries says what the button will show (the counterpart's language by
  # name and its role) and names the other counterparts; the parallel
  # record says how the two sides meet (folio marks, shared citations, or
  # whole works only) and labels each row's grain. Every message a reader
  # can see is plain words — no flags, no bare codes, no addresses as
  # instructions.
  class ToolsShowParallelTest < Minitest::Test
    include StoreTestDB

    TIBETAN = "urn:nabu:derge-kangyur:toh846a"
    ENGLISH = "urn:nabu:e84000:toh846a"

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      @journal = Nabu::Store::LinksJournal.migrate!(Nabu::Store::LinksJournal.connect("sqlite::memory:"))
      @source = Nabu::Store::Source.create(slug: "src", name: "Source", adapter_class: "TestAdapter",
                                           license_class: "open", enabled: true)
    end

    def teardown
      @fulltext.disconnect
      @journal.disconnect
    end

    def lects
      @lects ||= Nabu::Lects.load(Nabu::TestSupport.fixtures("nabu-lects"))
    end

    def call(args)
      tools = Nabu::MCP::Tools.new(catalog: @catalog, fulltext: @fulltext, links: @journal, lects: lects)
      text = tools.call("nabu_show", args)[:content][0][:text]
      JSON.parse(text)
    rescue JSON::ParserError
      text
    end

    def document(urn, language, passages)
      row = Nabu::Store::Document.create(source_id: @source.id, urn: urn, title: urn.split(":").last,
                                         language: language, content_sha256: "x", revision: 1)
      passages.each_with_index do |(suffix, text, annotations), index|
        Nabu::Store::Passage.create(document_id: row.id, urn: "#{urn}:#{suffix}", sequence: index,
                                    language: language, text: text, text_normalized: text,
                                    annotations_json: JSON.generate(annotations || {}),
                                    content_sha_raw: "x", revision: 1)
      end
      row
    end

    def link(from, to)
      run_id = Nabu::Store::LinksJournal.record_run!(@journal, producer: "e84000", scope: "e84000",
                                                               params: { kind: "translation" }, code_version: "t")
      Nabu::Store::LinksJournal.write_edge!(@journal, from_urn: from, to_urn: to, kind: "translation",
                                                      score: nil, run_id: run_id, detail: "translates")
    end

    def seed_pair
      document(TIBETAN, "xct", [["3b.1", "ཀ"], ["3b.2", "ཁ"], ["4a.1", "ག"], ["4a.2", "ང"]])
      document(ENGLISH, "en", [["s.1", "Summary."], ["1.1", "One.", { "folios" => ["3b"] }],
                               ["1.2", "Two.", { "folios" => %w[3b 4a] }], ["1.3", "Three.", { "folios" => ["4a"] }]])
      link(ENGLISH, TIBETAN)
    end

    def flagless(text)
      refute_match(/--[a-z]/, text.to_s)
      refute_match(/urn:/, text.to_s)
    end

    # -- the button says what it will show ---------------------------------------

    def test_an_english_passage_offers_its_tibetan_original_by_name
      seed_pair

      offer = call({ "urn" => "#{ENGLISH}:1.3" }).fetch("translation_offer")
      assert_equal "xct", offer.fetch("language")
      assert_equal "Classical Tibetan", offer.fetch("language_name")
      assert_equal "original", offer.fetch("role")
      assert_equal "Classical Tibetan original beside it", offer.fetch("label")
      assert_empty offer.fetch("others")
    end

    def test_a_tibetan_passage_offers_its_english_translation
      seed_pair

      offer = call({ "urn" => "#{TIBETAN}:4a.1" }).fetch("translation_offer")
      assert_equal "English translation beside it", offer.fetch("label")
    end

    def test_a_passage_with_no_counterpart_carries_no_offer
      document("urn:nabu:src:lonely", "lat", [%w[1 sola]])
      refute call({ "urn" => "urn:nabu:src:lonely:1" }).key?("translation_offer")
    end

    def test_a_work_with_three_counterparts_offers_the_rest
      document("urn:nabu:itant:oscan-2", "osc", [%w[1 pakis]])
      document("urn:nabu:itant:oscan-2-ita", "ita", [%w[1 Pacio]])
      document("urn:nabu:itant:oscan-2-eng", "eng", [%w[1 Pakis]])

      offer = call({ "urn" => "urn:nabu:itant:oscan-2-eng:1" }).fetch("translation_offer")
      assert_equal "Oscan original beside it", offer.fetch("label")
      assert_equal([["ita", "Italian", "Italian beside it"]],
                   offer.fetch("others").map { |o| o.values_at("language", "language_name", "label") })

      body = call({ "urn" => "urn:nabu:itant:oscan-2-eng:1", "parallel" => true })
      assert_equal "osc", body.dig("right", "language")
      assert_equal(["Italian beside it"], body.fetch("other_counterparts").map { |o| o["label"] })
    end

    # Two English Iliads by two translators: the record names the shown
    # translation's translator and the other one beside it, with its urn.
    def test_another_translation_of_the_language_shown_is_named_with_its_translator
      document("urn:cts:greekLit:tlg0012.tlg001.perseus-grc2", "grc", [["1.1", "μῆνιν ἄειδε θεὰ"]])
      butler = document("urn:cts:greekLit:tlg0012.tlg001.perseus-eng4", "eng", [["1.1", "Sing, O goddess, the anger"]])
      murray = document("urn:cts:greekLit:tlg0012.tlg001.perseus-eng3", "eng", [["1.1", "The wrath sing, goddess"]])
      butler.update(metadata_json: JSON.generate("translator" => "Samuel Butler"))
      murray.update(metadata_json: JSON.generate("translator" => "Augustus Taber Murray"))

      body = call({ "urn" => "urn:cts:greekLit:tlg0012.tlg001.perseus-grc2:1.1", "parallel" => true })
      assert_equal "Samuel Butler", body.dig("right", "translator")
      refute body.fetch("left").key?("translator"), "the original names no translator"
      other = body.fetch("other_counterparts").find { |entry| entry["urn"] }
      assert_equal ["eng", "urn:cts:greekLit:tlg0012.tlg001.perseus-eng3", "Augustus Taber Murray",
                    "English, Augustus Taber Murray's translation"],
                   other.values_at("language", "urn", "translator", "label")
      assert_equal "Augustus Taber Murray",
                   call({ "urn" => "urn:cts:greekLit:tlg0012.tlg001.perseus-eng3:1.1" }).fetch("translator")
    end

    # -- the parallel record: the passage's own counterpart, its grain named -----

    def test_from_the_english_page_the_tibetan_folio_is_shown_with_its_grain
      seed_pair

      body = call({ "urn" => "#{ENGLISH}:1.3", "parallel" => true })
      assert_equal "parallel", body.fetch("type")
      assert_equal "folio", body.fetch("alignment")
      row = body.fetch("rows").fetch(0)
      assert_equal "ག ང", row.dig("right", "text")
      assert_equal "folio 4a", row.fetch("label")
      flagless(body["note"])
    end

    def test_a_whole_work_pair_is_said_plainly_and_opened_approximately
      document(TIBETAN, "xct", (1..40).map { |n| ["#{(n / 8) + 1}a.#{(n % 8) + 1}", "line#{n}"] })
      document(ENGLISH, "en", (1..10).map { |n| ["1.#{n}", "Para #{n}."] })
      link(ENGLISH, TIBETAN)

      body = call({ "urn" => "#{ENGLISH}:1.9", "parallel" => true })
      assert_equal "whole_work", body.fetch("alignment")
      assert_match(/not marked/, body.fetch("alignment_note"))
      flagless(body.fetch("alignment_note"))
      row = body.fetch("rows").fetch(0)
      assert row.fetch("approximate")
      assert_match(/approximate/, row.fetch("label"))
      refute_match(/\bline1\b/, row.dig("right", "text"))
    end

    # The page reads these keys under these names (a renamed key would leave
    # the button or the note silently blank).
    def test_the_read_page_reads_the_keys_the_record_carries
      app = File.read(File.join(Nabu::UI::App::PUBLIC_DIR, "app.js"), encoding: Encoding::UTF_8)
      ["data.translation_offer", "offer.others", "choice.label", "choice.language_name", "choice.language",
       "data.alignment_note", "row.label", "row.approximate"].each do |key|
        assert_includes app, key
      end
    end

    # -- a parallel a source states (SuttaCentral: SN 56.11 ↔ Toh 337) ----------

    def seed_stated_parallel
      @source.update(slug: "suttacentral", name: "SuttaCentral — bilara-data segmented canon")
      document("urn:nabu:suttacentral:sn56.11", "pli",
               [["2.1", "“Dveme, bhikkhave, antā pabbajitena na sevitabbā."], ["2.2", "Katame dve?"]])
      document("urn:nabu:suttacentral:sn56.11-en", "eng",
               [["2.1", "“Mendicants, these two extremes should not be cultivated by one gone forth."]])
      document("urn:nabu:derge-kangyur:toh337", "xct",
               [["275a.6", "༄༅། །རྒྱ་གར་སྐད་དུ།"], ["277a.4", "མདོ་རྫོགས་སོ།།"]])
      run_id = Nabu::Store::LinksJournal.record_run!(@journal, producer: "suttacentral", scope: "suttacentral",
                                                               params: { kind: "reference" }, code_version: "t")
      Nabu::Store::LinksJournal.write_edge!(@journal, from_urn: "urn:nabu:suttacentral:sn56.11",
                                                      to_urn: "urn:nabu:suttacentral:d337", kind: "reference",
                                                      score: nil, run_id: run_id,
                                                      detail: "parallels sn56.11 ↔ ~d337#sa275a6-#sa277a4")
    end

    def test_a_pali_passage_offers_its_tibetan_parallel_in_words
      seed_stated_parallel

      offer = call({ "urn" => "urn:nabu:suttacentral:sn56.11:2.1" }).fetch("translation_offer")
      assert_equal "English translation beside it", offer.fetch("label")
      assert_equal([["xct", "parallel", "Classical Tibetan parallel beside it"]],
                   offer.fetch("others").map { |o| o.values_at("language", "role", "label") })
    end

    def test_the_tibetan_parallel_is_shown_at_the_place_suttacentral_states
      seed_stated_parallel

      body = call({ "urn" => "urn:nabu:suttacentral:sn56.11:2.1", "parallel" => true, "parallel_lang" => "xct" })
      assert_equal "urn:nabu:derge-kangyur:toh337", body.dig("right", "urn")
      assert_equal "stated", body.fetch("alignment")
      assert_equal "parallel", body.fetch("role")
      assert_equal "SuttaCentral", body.fetch("stated_by")
      assert_match(/parallel, not a translation/, body.fetch("alignment_note"))
      flagless(body.fetch("alignment_note"))
      row = body.fetch("rows").fetch(0)
      assert_match(/Dveme/, row.dig("left", "text"))
      assert_equal "༄༅། །རྒྱ་གར་སྐད་དུ། མདོ་རྫོགས་སོ།།", row.dig("right", "text")
      assert_match(/folio lines 275a\.6–277a\.4/, row.fetch("label"))
      flagless(row.fetch("label"))
    end

    # -- refusals in words --------------------------------------------------------

    def test_a_language_the_link_cannot_serve_is_refused_in_words
      seed_pair

      text = call({ "urn" => "#{ENGLISH}:1.3", "parallel" => true, "parallel_lang" => "lat" })
      text = text.to_s if text.is_a?(Hash)
      flagless(text)
      assert_match(/Classical Tibetan/, text)
    end

    def test_a_language_not_held_names_what_is_held_in_words
      document("urn:nabu:itant:oscan-2", "osc", [%w[1 pakis]])
      document("urn:nabu:itant:oscan-2-ita", "ita", [%w[1 Pacio]])

      text = call({ "urn" => "urn:nabu:itant:oscan-2:1", "parallel" => true, "parallel_lang" => "deu" })
      text = text.fetch("note") if text.is_a?(Hash)
      flagless(text)
      assert_match(/Italian/, text)
    end
  end
end
