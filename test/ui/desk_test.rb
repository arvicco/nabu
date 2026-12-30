# frozen_string_literal: true

require "test_helper"
require "json"
require "tmpdir"

module UI
  # Nabu::UI::Desk — the answers of the Vocabulary and Saved sets screens
  # that no assistant tool gives: a text's vocabulary (Query::Vocab), the
  # formulas of a slice (Query::Formulas), the reader's notes
  # (Query::Notes) and the saved result sets (SavedSetShelf, written only
  # by the command line's own --save). Run over an in-memory catalog and
  # fulltext index built by the real Indexer; the command line the sets
  # run is a recorded stand-in, so no process is started.
  class DeskTest < Minitest::Test
    include StoreTestDB

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      @open = Nabu::Store::Source.create(slug: "proiel", name: "PROIEL", adapter_class: "TestAdapter",
                                         license_class: "attribution")
      @closed = Nabu::Store::Source.create(slug: "private", name: "Private", adapter_class: "TestAdapter",
                                           license_class: "restricted")
      @dir = Dir.mktmpdir("nabu-desk-sets")
      @runs = []
    end

    def teardown
      @fulltext.disconnect
      FileUtils.rm_rf(@dir)
    end

    def document(urn, source: @open, language: "lat")
      Nabu::Store::Document.create(source_id: source.id, urn: urn, title: urn.split(":").last, language: language,
                                   content_sha256: "x", revision: 1, withdrawn: false)
    end

    def passage(doc, urn, sequence, lemmas, language: "lat")
      text = lemmas.join(" ")
      Nabu::Store::Passage.create(
        document_id: doc.id, urn: urn, sequence: sequence, language: language, text: text,
        text_normalized: Nabu::Normalize.search_form(text, language: language),
        annotations_json: JSON.generate({ "tokens" => lemmas.map { |l| { "lemma" => l, "form" => l } } }),
        content_sha_raw: "x", revision: 1, withdrawn: false
      )
    end

    def seed!
      background = document("urn:d:bg")
      30.times { |i| passage(background, "urn:d:bg:#{i}", i, %w[et sum]) }
      bellum = document("urn:d:bellum")
      passage(bellum, "urn:d:bellum:1", 1, %w[hostis et unicus])
      passage(bellum, "urn:d:bellum:2", 2, %w[hostis et rarus])
      passage(bellum, "urn:d:bellum:3", 3, %w[hostis et])
      secret = document("urn:d:secret", source: @closed)
      passage(secret, "urn:d:secret:1", 1, %w[arcanum arcanum arcanum])
      passage(secret, "urn:d:secret:2", 2, %w[arcanum arcanum arcanum])
      passage(secret, "urn:d:secret:3", 3, %w[arcanum arcanum arcanum])
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
    end

    def runner(output = nil, &block)
      lambda do |argv|
        @runs << argv
        block ? block.call(argv) : output
      end
    end

    def desk(run: runner(""))
      Nabu::UI::Desk.new(catalog: -> { @catalog }, fulltext: -> { @fulltext }, sets_dir: @dir, runner: run)
    end

    def data(result)
      refute result[:isError], result.dig(:content, 0, :text)
      JSON.parse(result.dig(:content, 0, :text))
    end

    def text(result) = result.dig(:content, 0, :text)

    # -- a text's vocabulary -----------------------------------------------------

    def test_a_texts_vocabulary_is_its_profile_with_the_command_that_prints_it
      seed!
      answer = data(desk.call("vocab", { "urn" => "urn:d:bellum", "limit" => 5 }))

      assert_equal "urn:d:bellum", answer["urn"]
      assert_equal 3, answer["passages"]
      assert_equal 8, answer["total_tokens"]
      assert_equal "hostis", answer["distinctive"].first["lemma"]
      assert_equal 3, answer["distinctive"].first["here"]
      assert_equal %w[rarus unicus], answer["hapax"].sort
      assert_equal "nabu vocab urn:d:bellum --limit 5", answer["command"]
    end

    def test_the_default_limit_is_not_written_into_the_command
      seed!
      assert_equal "nabu vocab urn:d:bellum", data(desk.call("vocab", { "urn" => "urn:d:bellum" }))["command"]
    end

    def test_a_restricted_texts_vocabulary_is_withheld
      seed!
      note = text(desk.call("vocab", { "urn" => "urn:d:secret" }))
      assert_match(/restricted/, note)
      refute_match(/arcanum/, note)
      note = text(desk.call("vocab", { "urn" => "urn:d:secret:2" }))
      assert_match(/restricted/, note, "a passage of a withheld document is withheld too")
    end

    def test_an_unknown_address_is_said_plainly
      seed!
      assert_match(/not found/, text(desk.call("vocab", { "urn" => "urn:d:nowhere" })))
    end

    def test_a_vocabulary_needs_an_address
      assert_raises(Nabu::MCP::Tools::InvalidArguments) { desk.call("vocab", {}) }
    end

    # -- formulas ----------------------------------------------------------------

    def test_the_formulas_of_a_slice_are_ranked_with_their_places
      doc = document("urn:d:verse", language: "ang")
      4.times do |i|
        passage(doc, "urn:d:verse:#{i}", i, ["hwaet we gardena in", "geardagum #{i}"].join(" ").split, language: "ang")
      end
      answer = data(desk.call("formulas", { "scope" => "urn:d:verse", "gram_size" => 4, "min_count" => 3 }))

      assert_equal 4, answer["passages"]
      top = answer["formulas"].first
      assert_equal "hwaet we gardena in", top["gram"]
      assert_equal 4, top["count"]
      refute_empty top["loci"]
      assert_equal "nabu formulas urn:d:verse", answer["command"]
    end

    def test_a_slice_holding_restricted_texts_is_not_mined_here
      seed!
      note = text(desk.call("formulas", { "scope" => "private" }))
      assert_match(/restricted/, note)
      refute_match(/arcanum/, note)
    end

    def test_a_slice_over_the_bound_is_left_to_the_command_line
      seed!
      small = Nabu::UI::Desk.new(catalog: -> { @catalog }, fulltext: -> { @fulltext }, sets_dir: @dir,
                                 formulas_max_passages: 10)
      note = text(small.call("formulas", { "scope" => "proiel" }))
      assert_match(/nabu formulas proiel/, note)
      assert_match(/33/, note, "the slice's size is said")
    end

    def test_a_gram_size_out_of_range_is_refused
      seed!
      assert_raises(Nabu::MCP::Tools::InvalidArguments) do
        desk.call("formulas", { "scope" => "proiel", "gram_size" => 12 })
      end
    end

    # -- notes -------------------------------------------------------------------

    def note!(urn, note, topic: "notes")
      @catalog[:urn_notes].insert(urn: urn, note: note, topic: topic, added: "2026-12-01", tags: nil,
                                  provenance: "local-notes/#{topic}.yml")
    end

    def test_the_readers_notes_are_listed_without_those_on_withheld_texts
      seed!
      note!("urn:d:bellum:1", "Collate first.")
      note!("urn:d:secret:1", "Private reading.")
      note!("urn:nabu:lang:chu", "A language note.", topic: "languages")
      answer = data(desk.call("notes", {}))

      assert_equal(["Collate first.", "A language note."], answer["rows"].map { |row| row["note"] })
      assert_equal 1, answer["withheld"]
      assert_equal "nabu note --list", answer["command"]
      narrowed = data(desk.call("notes", { "topic" => "languages", "limit" => 5 }))
      assert_equal(["A language note."], narrowed["rows"].map { |row| row["note"] })
      assert_equal "nabu note --list --topic languages --limit 5", narrowed["command"]
    end

    # -- saved result sets -------------------------------------------------------

    def saved!(name, command: "search", arguments: ["arma"], options: { "lang" => "lat" })
      record = Nabu::Query::SavedSet::Record.new(
        name: name, command: command, arguments: arguments, options: options,
        command_line: "nabu #{command} #{arguments.join(' ')} --lang lat", saved_on: "2026-12-28",
        nabu_version: "1.10.0", state_id: "abc123", state_since: "2026-12-27", total: 2,
        addresses: ["urn:d:bellum:1", "urn:d:bellum:2"]
      )
      Nabu::SavedSetShelf.new(dir: @dir).write(record)
    end

    def test_the_saved_sets_are_listed_with_their_citations
      saved!("arma")
      answer = data(desk.call("sets", {}))
      row = answer["sets"].first

      assert_equal "arma", row["name"]
      assert_equal "nabu search arma --lang lat", row["command_line"]
      assert_equal "2 hits", row["total_label"]
      assert_equal({ "lang" => "lat" }, row["options"])
      assert_match(/\ANabu result set "arma": nabu search arma --lang lat — 2 hits, library state abc123/,
                   row["citation"])
      assert_equal "nabu rerun --list", answer["command"]
    end

    def test_no_saved_sets_is_an_empty_list
      assert_equal [], data(desk.call("sets", {}))["sets"]
    end

    # Saving runs the command line's own --save on the line the page
    # showed, so the set holds what that command prints, written by its
    # one gateway.
    def test_saving_runs_the_pages_command_with_save
      said = "arma  …\nsaved \"arma\": 2 hits · library state abc123 (2026-12-27)\n" \
             "cite: Nabu result set \"arma\": nabu search arma --lang lat --limit 20 — 2 hits.\n"
      answer = data(desk(run: runner(said)).call(
                      "set_save", { "name" => "arma", "screen" => "search",
                                    "args" => { "query" => "arma", "lang" => "lat", "limit" => 20,
                                                "total" => true, "offset" => 0 } }
                    ))

      assert_equal [["search", "arma", "--lang", "lat", "--limit", "20", "--save", "arma"]], @runs
      assert_equal "arma", answer["name"]
      assert_equal "nabu search arma --lang lat --limit 20 --save arma", answer["command"]
      assert_match(/\Asaved "arma": 2 hits/, answer["saved"])
      assert_match(/\ANabu result set "arma"/, answer["citation"])
    end

    def test_a_concordance_and_a_lemma_save_through_their_own_commands
      run = runner("saved \"x\": 1 matching passage\ncite: Nabu result set \"x\".\n")
      d = desk(run: run)
      d.call("set_save", { "name" => "x", "screen" => "concord",
                           "args" => { "lemma" => "pietas", "lang" => "lat", "from" => -300, "limit" => 25 } })
      d.call("set_save", { "name" => "y", "screen" => "lemma", "args" => { "lemma" => "pietas", "language" => "lat" } })

      assert_equal ["concord", "--lemma", "pietas", "--lang", "lat", "--from=-300", "--limit", "25", "--save", "x"],
                   @runs[0]
      assert_equal ["lemma", "pietas", "--lang", "lat", "--save", "y"], @runs[1]
    end

    # A search kept to the better texts saves with its Text choice.
    def test_a_search_kept_by_text_quality_saves_with_it
      d = desk(run: runner("saved\n"))
      d.call("set_save", { "name" => "q", "screen" => "search",
                           "args" => { "query" => "arma", "quality" => "edited", "limit" => 20 } })

      assert_equal ["search", "arma", "--quality", "edited", "--limit", "20", "--save", "q"], @runs.first
    end

    def test_a_word_that_starts_with_a_dash_is_never_read_as_an_option
      d = desk(run: runner("saved\n"))
      d.call("set_save", { "name" => "dash", "screen" => "search", "args" => { "query" => "--db=/tmp/x" } })
      assert_equal ["search", "--limit", "10", "--save", "dash", "--", "--db=/tmp/x"], @runs.first
    end

    def test_saving_refuses_a_bad_name_another_screen_and_a_stranger_argument
      d = desk
      assert_raises(Nabu::MCP::Tools::InvalidArguments) do
        d.call("set_save", { "name" => "../x", "screen" => "search", "args" => { "query" => "a" } })
      end
      assert_raises(Nabu::MCP::Tools::InvalidArguments) do
        d.call("set_save", { "name" => "x", "screen" => "define", "args" => { "lemma" => "a" } })
      end
      error = assert_raises(Nabu::MCP::Tools::InvalidArguments) do
        d.call("set_save", { "name" => "x", "screen" => "concord", "args" => { "query" => "a", "out" => "/tmp/f" } })
      end
      assert_match(/out/, error.message)
      assert_empty @runs, "nothing was run"
    end

    def test_a_failed_save_is_said_with_the_commands_own_words
      failing = lambda do |_argv|
        raise Nabu::Shell::Error.new("failed", status: 1, stderr: "search: no index — run nabu sync\n")
      end
      note = text(desk(run: failing).call("set_save", { "name" => "x", "screen" => "search",
                                                        "args" => { "query" => "a" } }))
      assert_match(/no index/, note)
    end

    def test_running_a_set_again_gives_the_commands_report
      saved!("arma")
      report = "rerun \"arma\": nabu search arma --lang lat\n  total: 2 → 3\nchanged: 1 added, 0 gone\n  + urn:d:x:1\n"
      answer = data(desk(run: runner(report)).call("set_rerun", { "name" => "arma" }))

      assert_equal [%w[rerun arma]], @runs
      assert_equal report.lines.map(&:chomp), answer["report"]
      assert_equal "nabu rerun arma", answer["command"]
    end

    def test_running_an_unknown_set_says_so_and_runs_nothing
      assert_match(/no saved result set named "gone"/, text(desk.call("set_rerun", { "name" => "gone" })))
      assert_empty @runs
    end
  end
end
