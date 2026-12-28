# frozen_string_literal: true

require "test_helper"
require "cgi"
require "json"
require "open3"
require "tmpdir"

module UI
  # The read screen's second panel — parallels and links beside the
  # passage — and the line naming a translation's translators. The answers
  # are the real tools' answers through the real handler (the routes the
  # page calls, read-only and argument-whitelisted); app.js is run under a
  # minimal stand-in for the browser's document
  # (test/ui/passage_connections_harness.js) and its panel read back: each
  # kind a heading with its count, each item a link into Read with its
  # label strip, and an honest line where a group is empty.
  class PassageConnectionsTest < Minitest::Test
    include StoreTestDB

    Request = Nabu::MCP::HttpTransport::Request
    HARNESS = File.expand_path("passage_connections_harness.js", __dir__)
    APP_JS = File.join(Nabu::UI::App::PUBLIC_DIR, "app.js")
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
      perseus = source("perseus-greek")
      document(perseus, GRC, "grc", [["1.1", PROEM], ["1.2", "ἣ μυρί᾽ Ἀχαιοῖς ἄλγε᾽ ἔθηκε"], ["1.3", "ἔθηκε"]])
      document(perseus, BUTLER, "eng", [["1.1", "Sing, O goddess, the anger"]], translator: "Samuel Butler")
      document(perseus, MURRAY, "eng", [["1.1", "The wrath sing, goddess"]], translator: "Augustus Taber Murray")
      document(source("scholia"), QUOTER, "grc", [["1", "ὁ ποιητής φησι #{PROEM}"], ["2", "οὐδὲν κοινὸν ἔχει τοῦτο"]])
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
      run_id = Nabu::Store::LinksJournal.record_run!(@journal, producer: "references", scope: "perseus-greek",
                                                               params: {}, code_version: "t/1")
      edge!("#{GRC}:1.1", "#{QUOTER}:1", "reference", run_id)
      edge!("#{GRC}:1.1", "#{GRC}:1.2", "formula", run_id)
      edge!("#{GRC}:1.1", "urn:nabu:gone:1", "formula", run_id)
      cite!
    end

    def teardown
      @fulltext.disconnect
      @journal.disconnect
    end

    def source(slug)
      Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: "TestAdapter", license_class: "attribution",
                                 enabled: true)
    end

    def document(source, urn, language, passages, translator: nil)
      row = Nabu::Store::Document.create(source_id: source.id, urn: urn, title: "Iliad", language: language,
                                         content_sha256: "x", revision: 1,
                                         metadata_json: JSON.generate(translator ? { "translator" => translator } : {}))
      passages.each_with_index do |(suffix, text), index|
        Nabu::Store::Passage.create(document_id: row.id, urn: "#{urn}:#{suffix}", sequence: index,
                                    language: language, text: text,
                                    text_normalized: Nabu::Normalize.search_form(text, language: language),
                                    annotations_json: "{}", content_sha_raw: "x", revision: 1)
      end
    end

    def edge!(from, to, kind, run_id)
      Nabu::Store::LinksJournal.write_edge!(@journal, from_urn: from, to_urn: to, kind: kind, score: 1.0,
                                                      run_id: run_id)
    end

    def cite!
      lexica = source("lexica")
      dictionary = @catalog[:dictionaries].insert(source_id: lexica.id, slug: "lsj", title: "A Greek-English Lexicon",
                                                  language: "grc")
      id = @catalog[:dictionary_entries].insert(dictionary_id: dictionary, urn: "urn:nabu:dict:lsj:n1", entry_id: "n1",
                                                key_raw: "μῆνις", headword: "μῆνις", headword_folded: "μηνισ",
                                                gloss: "wrath", body: "μῆνις", content_sha256: "x")
      @catalog[:dictionary_citations].insert(dictionary_entry_id: id, seq: 0, urn_raw: "#{ILIAD}:1.1",
                                             cts_work: ILIAD, citation: "1.1", label: "Il. 1.1")
    end

    def app(journal: @journal)
      tools = Nabu::MCP::Tools.new(catalog: @catalog, fulltext: @fulltext, links: journal,
                                   lects: Nabu::Lects.load(Nabu::TestSupport.fixtures("nabu-lects")))
      Nabu::UI::App.new(tools: tools, port: 8790)
    end

    def answer(endpoint, args, server: app)
      request = Request.new(verb: "POST", path: "/api/#{endpoint}", body: JSON.generate(args),
                            headers: { "host" => "127.0.0.1:8790", "content-type" => "application/json" })
      response = server.call(request)
      [response.status, JSON.parse(response.body)]
    end

    # The panel's two calls, as connectionsPanel makes them.
    def panel(urn, server: app)
      { parallels: answer("parallels", { "urn" => urn, "limit" => 10 }, server: server).last,
        links: answer("links", { "urn" => urn, "limit" => 8 }, server: server).last }
    end

    def rendered(answers)
      Dir.mktmpdir("nabu-panel") do |dir|
        path = File.join(dir, "answers.json")
        File.write(path, JSON.generate(answers))
        out, err, status = Open3.capture3("node", HARNESS, APP_JS, path)
        assert status.success?, "the harness ran app.js: #{err}"
        JSON.parse(out)
      end
    end

    def headings(blocks) = blocks.select { |b| b["tag"] == "h3" }.map { |b| b["text"] }
    def notes(blocks) = blocks.select { |b| b["tag"] == "p" }.map { |b| b["text"] }
    def read_href(urn) = "#read?urn=#{CGI.escape(urn)}"

    # An item's links into Read: the label strip's language label, which
    # opens the language's card, is asserted on its own.
    def reading_links(item)
      item["links"].map { |l| l["href"] }.reject { |href| href.start_with?("#language?") }
    end

    # -- the routes ---------------------------------------------------------------

    def test_the_routes_take_the_readers_arguments_and_refuse_the_rest
      assert_equal 200, answer("parallels", { "urn" => "#{GRC}:1.1", "lang" => "grc", "limit" => 5 }).first
      assert_equal 200, answer("links", { "urn" => "#{GRC}:1.1", "limit" => 5 }).first
      %w[include_restricted explain license lect].each do |switch|
        status, body = answer("parallels", { "urn" => "#{GRC}:1.1", switch => true })
        assert_equal 400, status, switch
        assert_match(/#{switch}/, body.fetch("error"))
      end
      status, = answer("links", { "urn" => "#{GRC}:1.1", "include_restricted" => true })
      assert_equal 400, status
    end

    # -- the panel ------------------------------------------------------------------

    def test_each_kind_is_a_counted_group_of_links_into_read_with_their_label_strips
      blocks = rendered(panel("#{GRC}:1.1")).fetch("blocks")

      assert_equal ["Sharing its wording (1)", "Cross-references (1)", "Shared formulas (2)",
                    "Cited in dictionaries (1)"], headings(blocks)
      lists = blocks.select { |b| b["tag"] == "ul" }
      assert_equal([read_href("#{QUOTER}:1")], reading_links(lists[0]["items"][0]))
      assert_equal([read_href("#{QUOTER}:1")], reading_links(lists[1]["items"][0]))
      assert_equal([read_href("urn:nabu:dict:lsj:n1")], reading_links(lists[3]["items"][0]))
      assert_includes lists[0]["items"][0]["links"].map { |l| l["href"] }, "#language?code=grc",
                      "the label strip names the language and opens its card"
      assert_includes lists[3]["items"][0]["text"], "μῆνις — A Greek-English Lexicon"
      assert_includes lists[3]["items"][0]["text"], "cited as Il. 1.1"
      lists.each do |list|
        list["labels"].each_with_index do |count, index|
          next if list["items"][index]["text"].include?("not held")

          assert_operator count, :>, 0, "every held item carries its label strip: #{list['items'][index]['text']}"
        end
      end
      gone = lists[2]["items"].find { |item| item["text"].include?("urn:nabu:gone:1") }
      assert_includes gone["text"], "(not held in the library)"
      assert_empty gone["links"], "a counterpart no longer held is no link"
    end

    def test_a_short_passage_says_it_is_too_short_to_compare
      blocks = rendered(panel("#{GRC}:1.3")).fetch("blocks")
      assert_includes notes(blocks), "This passage is too short to compare: four words in a row are needed."
      assert_includes notes(blocks), "No links are recorded for this passage."
      assert_includes notes(blocks), "No dictionary held cites this passage."
    end

    def test_a_passage_of_a_source_no_run_has_read_says_the_empty_list_proves_nothing
      blocks = rendered(panel("#{QUOTER}:2")).fetch("blocks")
      assert_includes notes(blocks), "No other passage held shares four words in a row with this one."
      assert_includes notes(blocks),
                      "No link-mining run has read the texts of scholia, so an empty list here does not mean " \
                      "this passage has no links."
    end

    def test_links_found_from_the_other_end_say_so
      blocks = rendered(panel("#{QUOTER}:1")).fetch("blocks")
      assert_includes headings(blocks), "Cross-references (1)"
      assert_includes notes(blocks), "No link-mining run has read the texts of scholia itself; the links above " \
                                     "were found from the passages they come from."
    end

    def test_a_library_with_no_links_mined_says_so
      blocks = rendered(panel("#{GRC}:1.1", server: app(journal: nil))).fetch("blocks")
      assert_includes notes(blocks), "No links have been mined on this library, so none can be shown."
    end

    # A long passage (a translation printed a page at a time) is compared
    # only when the reader asks: the panel says why and offers the button;
    # its links and citations are shown at once.
    def test_a_long_passage_is_compared_only_when_asked
      answers = panel("#{GRC}:1.1").merge(parallels: nil, long_words: 640)
      blocks = rendered(answers).fetch("blocks")
      assert_includes notes(blocks).join("\n"), "This passage is long (640 words)."
      assert_includes blocks.map { |b| b["text"] }, "Look for passages sharing its wording"
      assert_includes headings(blocks), "Cross-references (1)"
      js = File.read(APP_JS, encoding: Encoding::UTF_8)
      assert_match(/const long = words > CONN_AUTO_WORDS/, js)
      assert_includes js, 'const parallels = long ? Promise.resolve(null) : api("parallels"'
    end

    # A passage up to forty words is compared at once (measured: such a
    # sentence answers in about three seconds); a long one compared on
    # part of its wording says so under the list.
    def test_a_passage_compared_on_part_of_its_wording_says_so
      answers = panel("#{GRC}:1.1")
      data = answers[:parallels].fetch("data").merge(
        "partial" => true,
        "compared" => { "runs" => 320, "runs_total" => 640, "rarest_first" => true, "rare_words" => 30,
                        "rare_words_total" => 41 }
      )
      blocks = rendered(answers.merge(parallels: answers[:parallels].merge("data" => data))).fetch("blocks")
      assert_includes notes(blocks).join("\n"),
                      "This long passage was compared on its 320 rarest runs of four words out of 640, " \
                      "and on 30 of its 41 rare words."
      js = File.read(APP_JS, encoding: Encoding::UTF_8)
      assert_includes js, "const CONN_AUTO_WORDS = 40;"
    end

    # A hit names its text's other passages sharing the wording, each a
    # link into Read, the rest counted; a text of the passage's own date
    # says so.
    def test_a_hit_names_its_texts_other_passages_sharing_the_wording
      answers = panel("#{GRC}:1.1")
      data = answers[:parallels].fetch("data")
      also = (1..4).map { |i| { "urn" => "urn:nabu:sblgnt:luke:22.3#{i}", "runs" => 3, "words" => "δωδεκα φυλασ" } }
      hit = data.fetch("hits").first.merge("also" => also, "also_total" => 6, "contemporary" => true)
      answers = answers.merge(parallels: answers[:parallels].merge("data" => data.merge("hits" => [hit])))
      item = rendered(answers).fetch("blocks").find { |b| b["tag"] == "ul" }.fetch("items").first

      assert_includes item["text"], "of the same date"
      assert_includes item["text"], "Also in this text: 22.31, 22.32, 22.33 and 3 more"
      assert_includes item["links"].map { |l| l["href"] }, read_href("urn:nabu:sblgnt:luke:22.31")
    end

    def test_the_panel_says_nothing_a_reader_should_not_see
      text = rendered(panel("#{GRC}:1.1")).fetch("blocks").map { |b| b["text"] }.join("\n")
      refute_match(/--[a-z]|nabu_|MCP|contract/, text)
    end

    # -- the other translators ----------------------------------------------------------

    def test_a_translation_names_its_translator_and_links_the_others_at_the_same_line
      _, body = answer("show", { "urn" => "#{GRC}:1.1", "parallel" => true })
      line = rendered({ parallel_view: body.fetch("data") }).fetch("translators")
      assert_equal "This translation is Samuel Butler's. Also translated by Augustus Taber Murray.", line["text"]
      assert_equal([read_href("#{MURRAY}:1.1")], line["links"].map { |l| l["href"] })
    end

    def test_the_read_screen_wires_the_panel_and_the_translators
      js = File.read(APP_JS, encoding: Encoding::UTF_8)
      read = js[/function passageView\(data\) \{.*?\n  \}\n/m]
      assert_includes read, "connectionsPanel(data)"
      assert_includes read, "data.translator"
      assert_includes js, 'api("parallels", { urn: data.urn, limit: 10 })'
      assert_includes js, 'api("links", { urn: data.urn, limit: 8 })'
      assert_includes js[/function otherCopies\(work\) \{.*?\n  \}\n/m], "other.translator"
      assert_includes js[/function parallelView\(data\) \{.*?\n  \}\n/m], "translatorsLine(data)"
      css = File.read(File.join(Nabu::UI::App::PUBLIC_DIR, "app.css"), encoding: Encoding::UTF_8)
      assert_includes css, ".read-side"
      assert_includes css, "aside.panel.conn"
    end
  end
end
