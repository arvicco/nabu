# frozen_string_literal: true

require "test_helper"
require "support/sign_search_shelves"
require "tmpdir"

module Query
  # Signs searched, not only looked up (Query::SignSearch through the sign
  # lookup's lenses): by component, by sense and by the Han readings the
  # reading lens does not search. Every answer is one counted list grouped
  # by script, read from the sign search index the builder made from the
  # fixture shelves and sign lists.
  class SignSearchTest < Minitest::Test
    include StoreTestDB
    include SignSearchShelves

    OSL = Nabu::TestSupport.fixtures("osl")
    SIGN_LIST = Nabu::SignList.load(File.join(OSL, "osl.asl"))
    HIEROGLYPHS = Nabu::Hieroglyphs.load(File.join(Nabu::TestSupport.fixtures("unikemet"), "Unikemet.txt"))

    def setup
      @catalog = load_sign_shelves(store_test_db)
      with_sign_canonical { |dir| Nabu::Store::SignSearch.rebuild!(catalog: @catalog, canonical_dir: dir) }
    end

    def lookup(catalog: @catalog)
      Nabu::Query::SignLookup.new(Nabu::Query::SignLookup::Sources.new(sign_list: SIGN_LIST, hieroglyphs: HIEROGLYPHS,
                                                                       catalog: catalog))
    end

    def only_group(answer)
      assert_equal 1, answer.groups.size, answer.groups.map(&:label).inspect
      answer.groups.first
    end

    def signs(group, script)
      group.payload.fetch("scripts").find { |row| row["script"] == script }&.fetch("hits")&.map { |hit| hit["sign"] }
    end

    # -- component ------------------------------------------------------------

    def test_every_han_character_containing_a_component
      group = only_group(lookup.run("木", as: "component"))
      assert_equal "component", group.as
      assert_equal "sign-component", group.lens
      assert_equal 6, group.count
      assert_equal %w[本 材 村 林 校 棄], signs(group, "han").sort
      assert_equal "木", signs(only_group(lookup.run("十", as: "component")), "han").first,
                   "a direct component (木 is ⿻十𠆢) before a deeper one (本 holds 十 inside 木)"
      assert_equal "sign-search", group.payload["kind"]
      hit = group.payload["scripts"].first["hits"].find { |row| row["sign"] == "林" }
      assert_equal "U+6797", hit["codepoint"], "each sign carries its code point"
      assert_equal "component", group.payload["search"]
      assert_equal "6 Han characters contain 木", group.summary
    end

    # The sign list writes a part of a compound's glyph that Unicode does
    # not encode as a Latin X (|AN.GU×KAK| is "𒀭X"): the record shows the
    # encoded part, never the letter as a character of the sign, and says
    # the glyph is partial.
    def test_a_glyph_part_the_sign_list_writes_as_x_is_no_character_of_the_sign
      hit = Nabu::Query::SignSearch::Hit.new(sign: "|AN.GU×KAK|", glyph: "𒀭X", field: "osl", text: nil, depth: 1,
                                             rank: 0, weight: 0)
      script = Nabu::Query::SignSearch::Script.new(script: "cuneiform", label: "cuneiform signs", as: "sign-name",
                                                   count: 1, hits: [hit])
      result = Nabu::Query::SignSearch::Result.new(search: "component", input: "AN", language: nil, terms: ["AN"],
                                                   scripts: [script], total: 1, offset: 0, limit: 10, note: nil,
                                                   order: nil, sources: [])
      row = Nabu::Query::SignSearch.json_payload(result).fetch("scripts").first.fetch("hits").first
      assert_equal "𒀭", row["glyph"]
      assert_equal "U+1202D", row["codepoint"]
      assert_equal true, row["glyph_partial"]
      lines = Nabu::Query::SignSearchLens.hit_lines("component", script)
      refute_match(/X/, lines.first.sub("|AN.GU×KAK|", ""))
    end

    def test_several_components_at_once_keep_the_characters_holding_all
      group = only_group(lookup.run("木亠", as: "component"))
      assert_equal %w[校 棄], signs(group, "han").sort
      assert_equal "2 Han characters contain 木 and 亠", group.summary
      assert_equal %w[校 棄], signs(only_group(lookup.run("木 亠", as: "component")), "han").sort, "spaced the same"
    end

    def test_every_cuneiform_compound_containing_a_sign
      group = only_group(lookup.run("ŠEŠ", as: "component"))
      assert_equal 5, group.count
      assert_includes signs(group, "cuneiform"), "|UD.ŠEŠ.KI|"
      assert_equal "sign-name", group.payload["scripts"].first["as"], "each line opens the sign's card"
      by_glyph = only_group(lookup.run("𒋀", as: "component"))
      assert_equal signs(group, "cuneiform").sort, signs(by_glyph, "cuneiform").sort, "the glyph names the same sign"
      ascii = only_group(lookup.run("szesz ki", as: "component"))
      assert_equal %w[|UD.ŠEŠ.KI| |ŠEŠ.KI|], signs(ascii, "cuneiform").sort
    end

    # -- sense -------------------------------------------------------------------

    def test_signs_meaning_a_word_are_one_list_grouped_by_script
      group = only_group(lookup.run("water", as: "sense"))
      scripts = group.payload["scripts"].to_h { |row| [row["script"], row["count"]] }
      assert_equal({ "hieroglyph" => 1, "han" => 1 }, scripts)
      assert_equal group.count, scripts.values.sum
      assert_match(/\A2 signs mean water — Egyptian hieroglyphs 1 · Han characters 1\z/, group.summary)
      hit = group.payload["scripts"].last["hits"].first
      assert_equal "瀾", hit["sign"]
      assert_equal "Baxter–Sagart gloss", hit["field"]
    end

    # Many hieroglyphs (the extended block above all) have no font on most
    # machines: each one is also named by its Gardiner code, on every
    # surface, so the list is readable without the glyph.
    def test_a_hieroglyph_is_named_by_its_code_beside_its_glyph
      group = only_group(lookup.run("water", as: "sense"))
      hit = group.payload["scripts"].find { |row| row["script"] == "hieroglyph" }["hits"].first
      assert_equal "𓈖", hit["glyph"]
      assert_equal "N35", hit["code"]
      lines = Nabu::Query::SignSearchLens.text_lines(group.result, group.payload)
      assert(lines.any? { |line| line.start_with?("  𓈖 N35  depicts: A ripple of water") }, lines.inspect)
      han = group.payload["scripts"].find { |row| row["script"] == "han" }["hits"].first
      refute han.key?("code"), "only a hieroglyph carries a code"
    end

    def test_the_cuneiform_glosses_answer_a_sense
      group = only_group(lookup.run("brother", as: "sense"))
      assert_includes signs(group, "cuneiform"), "ŠEŠ"
    end

    def test_a_sense_with_several_words_keeps_glosses_carrying_all
      group = only_group(lookup.run("narrow pass", as: "sense"))
      assert_equal %w[隘], signs(group, "han")
    end

    def test_an_exact_gloss_ranks_before_a_word_inside_a_longer_one
      group = only_group(lookup.run("sky", as: "sense"))
      assert_equal %w[天], signs(group, "han")
    end

    # -- readings ------------------------------------------------------------------

    def test_han_readings_by_language
      cantonese = only_group(lookup.run("jat", as: "cantonese"))
      assert_equal %w[一], signs(cantonese, "han")
      assert_equal "Cantonese reading", cantonese.label
      assert_equal "1 Han character is read jat in Cantonese", cantonese.summary
      assert_equal %w[一], signs(only_group(lookup.run("jat1", as: "cantonese")), "han")
      assert_equal 0, only_group(lookup.run("jat2", as: "cantonese")).count, "a tone number keeps its tone"
      assert_equal %w[一], signs(only_group(lookup.run("IL", as: "korean")), "han")
      assert_equal %w[一], signs(only_group(lookup.run("일", as: "korean")), "han")
      assert_equal %w[一], signs(only_group(lookup.run("nhat", as: "vietnamese")), "han")
      assert_equal %w[一], signs(only_group(lookup.run("nhất", as: "vietnamese")), "han")
      assert_includes signs(only_group(lookup.run("'oj", as: "middle-chinese")), "han"), "埃"
      assert_includes signs(only_group(lookup.run("*qˤə", as: "old-chinese")), "han"), "埃"
    end

    # -- under "any" -----------------------------------------------------------------

    def test_a_search_answers_any_only_when_nothing_else_did
      sense = lookup.run("brother")
      assert_equal ["sense"], sense.groups.map(&:as)
      components = lookup.run("木亠")
      assert_equal ["component"], components.groups.map(&:as)
      assert_equal ["cantonese"], lookup.run("jat1").groups.map(&:as)
      assert_equal ["sign-name"], lookup.run("SZESZ").groups.map(&:as), "a sign name is never searched as a sense"
    end

    def test_a_search_that_finds_nothing_says_so_when_asked
      group = only_group(lookup.run("zzzz", as: "sense"))
      assert_equal 0, group.count
      assert_equal "No held sign has a gloss meaning zzzz.", group.payload["note"]
      assert_empty lookup.run("zzzz").groups, "under any it stays silent"
    end

    def test_an_unbuilt_index_is_said_never_a_false_miss
      bare = store_test_db
      group = only_group(lookup(catalog: bare).run("water", as: "sense"))
      assert_equal 0, group.count
      assert_equal Nabu::Query::SignSearchLens::NOT_BUILT, group.payload["note"]
      assert_empty lookup(catalog: bare).run("brother").groups
    end

    # -- paging and the record ---------------------------------------------------------

    def test_a_long_list_pages_per_script
      first = only_group(lookup.run("木", as: "component", limit: 2))
      assert_equal 6, first.count
      assert_equal 2, signs(first, "han").size
      rest = only_group(lookup.run("木", as: "component", limit: 2, offset: 2))
      assert_empty signs(first, "han") & signs(rest, "han")
    end

    def test_among_equals_the_most_attested_comes_first
      Dir.mktmpdir do |dir|
        path = File.join(dir, "fulltext.sqlite3")
        fulltext = Sequel.connect("sqlite://#{path}")
        fulltext.create_table(:char_postings) do
          Integer :source_id
          String :char
          String :language
          Integer :docs
        end
        fulltext[:char_postings].import(%i[source_id char language docs], [[1, "棄", "lzh", 40], [1, "林", "lzh", 3]])
        fulltext.disconnect
        with_sign_canonical do |canonical|
          Nabu::Store::SignSearch.rebuild!(catalog: @catalog, canonical_dir: canonical, fulltext_path: path)
        end
      end
      group = only_group(lookup.run("木", as: "component"))
      assert_equal %w[棄 林], signs(group, "han").first(2)
      assert_equal "attestation", group.payload["order"]
    end

    def test_the_record_names_its_sources
      group = only_group(lookup.run("water", as: "sense"))
      slugs = group.payload["sources"].map { |row| row["slug"] }
      assert_includes slugs, "baxter-sagart-oc"
      assert_includes slugs, "unikemet"
    end

    def test_the_command_line_lines
      group = only_group(lookup.run("water", as: "sense"))
      lines = Nabu::Query::SignSearchLens.text_lines(group.result, group.payload)
      assert_equal group.summary, lines.first
      assert_includes lines, "Han characters (1):"
      assert(lines.any? { |line| line.include?("瀾  Baxter–Sagart gloss: water in which rice has been washed") })
    end

    def test_the_qualifiers_are_in_the_closed_vocabulary
      %w[component sense cantonese korean vietnamese middle-chinese old-chinese].each do |word|
        assert Nabu::Query::SignLookup::QUALIFIERS.key?(word), word
      end
      assert_equal "sense", Nabu::Query::SignLookup.qualifier("meaning")
    end
  end
end
