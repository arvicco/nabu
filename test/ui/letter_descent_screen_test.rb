# frozen_string_literal: true

require "test_helper"
require "cgi"
require "json"
require "open3"
require "tmpdir"
require "support/letter_descent_shelf"

module UI
  # A letter's descent on the Descent screen: the sign tool's real answer
  # through the real handler (the route takes `descent`), drawn by the same
  # routine that draws a word's line (app.js run under a minimal stand-in
  # for the browser's document, test/ui/letter_descent_harness.js). Every
  # box opens the letter's sign card; the table beside the drawing carries
  # every step with the entry that states it.
  class LetterDescentScreenTest < Minitest::Test
    include StoreTestDB
    include LetterDescentShelf

    Request = Nabu::MCP::HttpTransport::Request
    HARNESS = File.expand_path("letter_descent_harness.js", __dir__)
    APP_JS = File.join(Nabu::UI::App::PUBLIC_DIR, "app.js")
    UCD = Nabu::Ucd.load(File.join(Nabu::TestSupport.fixtures("ucd"), "UnicodeData.txt"))

    def setup
      @catalog = class_template_db { |db| with_letter_descent_library(db) }
    end

    def answer(args)
      tools = Nabu::MCP::Tools.new(catalog: @catalog, fulltext: nil, ucd: UCD)
      request = Request.new(verb: "POST", path: "/api/char", body: JSON.generate(args),
                            headers: { "host" => "127.0.0.1:8790", "content-type" => "application/json" })
      response = Nabu::UI::App.new(tools: tools, port: 8790).call(request)
      [response.status, JSON.parse(response.body)]
    end

    def rendered(body)
      Dir.mktmpdir("nabu-letter-descent") do |dir|
        path = File.join(dir, "answer.json")
        File.write(path, JSON.generate(body))
        out, err, status = Open3.capture3("node", HARNESS, APP_JS, path)
        assert status.success?, "the harness ran app.js: #{err}"
        JSON.parse(out)
      end
    end

    def sign_href(glyph) = "#sign?q=#{CGI.escape(glyph)}"

    def test_the_route_takes_descent
      status, body = answer({ "query" => "𐌀", "descent" => true })
      assert_equal 200, status
      assert_equal "letter-descent", body.dig("data", "kind")
    end

    def test_every_box_of_the_drawing_opens_its_letters_sign_card
      _status, body = answer({ "query" => "𐌀", "descent" => true })
      out = rendered(body)
      glyphs = body.dig("data", "descent", "nodes").map { |node| node["sign"] }
      assert_equal glyphs.size, out["boxes"].size
      glyphs.each do |glyph|
        box = out["boxes"].find { |b| b["links"].any? { |link| link["href"] == sign_href(glyph) } }
        refute_nil box, "the box of #{glyph} links to its sign card"
      end
      assert_includes out["paths"].join(" "), "e-inh", "a step the entries word as “from” is drawn solid"
    end

    def test_the_table_carries_every_step_with_the_entry_that_states_it
      _status, body = answer({ "query" => "𐌀", "descent" => true })
      record = body.fetch("data")
      rows = rendered(body)["rows"]
      assert_equal %w[Letter Script Step], rows.first["cells"].first(3)
      steps = rows.drop(1)
      assert_equal record["up"].size + record["other_parents"].size + record["down"].size, steps.size
      alpha = steps.find { |row| row["cells"][2].start_with?("up: 𐌀") }
      assert_match(/Α \(A, “alpha”\)/, alpha["cells"][0])
      assert(alpha["links"].any? { |link| link["href"] == sign_href("Α") })
      assert_match(/A — its etymology: “from the Ancient Greek letter Α/, alpha["cells"][3])
      rune = steps.find { |row| row["cells"][0].start_with?("ᚨ") }
      assert_match(/its descendants list/, rune["cells"][3])
    end

    def test_one_letter_is_told_from_a_word
      assert_equal [true, true, true, true, false, false],
                   rendered(answer({ "query" => "𐌀", "descent" => true }).last)["letters"]
    end
  end
end
