# frozen_string_literal: true

require "test_helper"
require "support/letter_descent_shelf"

module Query
  # Query::LetterDescent — a letter's chain up to the earliest ancestor
  # the held entries name and its tree down, by script, each step citing
  # the entries it was read from; the record the command line prints, the
  # sign tool serves and the Descent screen draws. Built on real records
  # of the held extraction, through the sign search index.
  class LetterDescentTest < Minitest::Test
    include StoreTestDB
    include LetterDescentShelf

    UCD = Nabu::Ucd.load(File.join(Nabu::TestSupport.fixtures("ucd"), "UnicodeData.txt"))

    def setup
      @catalog = class_template_db { |db| with_letter_descent_library(db) }
    end

    def run_descent(glyph) = Nabu::Query::LetterDescent.new(catalog: @catalog, ucd: UCD).run(glyph)

    def test_the_chain_up_reaches_the_earliest_letter_the_entries_name
      record = run_descent("A")
      assert_equal(%w[𐌀 Α 𐤀 𓃾], record["up"].map { |edge| edge["parent"] })
      assert_equal "𓃾", record.dig("earliest", "glyph")
      assert_equal "Phoenician", record["up"][2]["parent_script"]
      assert_equal "Old Italic", record["up"][0]["parent_script"]
      assert_equal "U+0041", record["codepoint"]
      assert_equal "LATIN CAPITAL LETTER A", record["name"]
    end

    def test_every_step_cites_the_entry_it_was_read_from
      step = run_descent("Α")["up"].first
      assert_equal "𐤀", step["parent"]
      assert_equal "derived from", step["relation"], "the direct wording before “ultimately from”"
      sources = step["sources"].to_h { |source| [source["entry"], source] }
      assert_equal %w[A 𐌀 𐤀], sources.keys.sort,
                   "A's and 𐌀's Translingual entries and the Phoenician entry of 𐤀 all state the step"
      assert_equal "derived from", sources.fetch("A")["relation"]
      assert_equal "ultimately from", sources.fetch("𐌀")["relation"]
      assert_match(/\Aurn:nabu:/, sources.fetch("A")["urn"])
      assert_equal "prose", sources.fetch("A")["read_from"]
    end

    def test_a_letter_with_no_entry_of_its_own_is_reached_through_the_entries_that_name_it
      record = run_descent("𐤀")
      children = record["down"].select { |edge| edge["depth"] == 1 }.map { |edge| edge["child"] }
      assert_includes children, "Α", "A's entry names Α as from 𐤀"
      assert_includes children, "𐡀", "א's entry: Aramaic 𐡀, ultimately from Phoenician 𐤀"
      assert_includes children, "ⰰ"
      deeper = record["down"].select { |edge| edge["depth"] > 1 }.map { |edge| edge["child"] }
      assert_includes deeper, "𐌀"
      assert_includes deeper, "A"
      assert_equal "Phoenician", record["script"]
    end

    def test_the_tree_down_follows_the_descendants_list_by_script
      record = run_descent("𑀅")
      devanagari = record["down"].find { |edge| edge["child"] == "अ" }
      assert_equal 1, devanagari["depth"]
      assert_equal %w[descendants prose], devanagari["sources"].map { |source| source["read_from"] }.sort,
                   "𑀅's Descendants list and अ's own etymology both state it"
      modi = record["down"].find { |edge| edge["child"] == "𑘁" }
      assert_equal "अ", modi["parent"]
      assert_equal 2, modi["depth"]
    end

    def test_a_hedged_parent_is_marked_and_other_parents_are_kept
      record = run_descent("𑀅")
      step = record["up"].first
      assert_equal "𐡀", step["parent"]
      assert step["uncertain"], "Possibly from Aramaic 𐡀"
    end

    def test_the_language_sections_join_the_translingual_entries
      record = run_descent("ω")
      assert_equal %w[Ω Ο 𐤏], record["up"].map { |edge| edge["parent"] }, "ω ← Ω ← Ο ← 𐤏"
      omicron = record["up"][1]
      assert_equal "variant of", omicron["relation"]
      assert_equal "wiktionary-grc", omicron["sources"].first["shelf"]
      assert_match(/\Aurn:nabu:dict:wiktionary-grc:Ω:character/, omicron["sources"].first["urn"])
      lines = Nabu::Query::LetterDescent.text_lines(record).join("\n")
      assert_match(/omicron/, lines, "the entries' name for Ο")
      assert_equal(%w[wiktionary-grc wiktionary-phn], record["attribution"].map { |row| row["source"] },
                   "only the shelves the steps cite are named")
      assert_equal "wiktionary-grc", record["source"]
    end

    def test_a_letter_the_entries_say_nothing_of_says_so
      record = run_descent("Ⱀ")
      assert_equal "The held entries name no parent or child letter for Ⱀ.", record["note"]
      assert_nil record["descent"]
      assert_match(/not a ruling/, record["limits"])
    end

    def test_the_drawing_is_the_word_descent_record_shape
      tree = run_descent("𐌀")["descent"]
      assert_equal "letter", tree["kind"]
      assert_equal %w[U+130FE U+10900 U+0391 U+10300], tree["walked"], "𓃾 → 𐤀 → Α → 𐌀, the earliest first"
      ids = tree["nodes"].map { |node| node["id"] }
      assert_includes ids, "U+0041", "the asked letter's own children are drawn"
      query = tree["nodes"].find { |node| node["query"] }
      assert_equal "𐌀", query["sign"]
      assert_equal "Old Italic", query["language_name"]
      edge = tree["edges"].find { |e| e["to"] == "U+0041" }
      assert_equal "U+10300", edge["from"]
      assert edge["tree"]
      assert_equal "wiktionary-mul", edge.dig("stated_by", "slug")
    end

    def test_the_command_line_lines_name_each_step_and_its_source_and_the_limits
      lines = Nabu::Query::LetterDescent.text_lines(run_descent("Α")).join("\n")
      assert_match(/up — to the earliest letter the entries name:/, lines)
      step = /Α ← derived from 𐤀 \(ʾ, “aleph”\) \[Phoenician\] — 𐤀 entry \(wiktionary-phn\), descendants list; /
      assert_match(/#{step.source}A entry, etymology; 𐌀 entry, etymology/, lines)
      assert_match(/down — /, lines)
      assert_match(/not a ruling of the library/, lines)
    end

    def test_without_the_index_the_record_says_it_is_not_built
      record = Nabu::Query::LetterDescent.new(catalog: store_test_db, ucd: UCD).run("A")
      assert_match(/not built/, record["note"])
    end
  end
end
