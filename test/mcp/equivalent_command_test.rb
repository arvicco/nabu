# frozen_string_literal: true

require "test_helper"
require "shellwords"

module MCP
  # The command line built for an answer (Nabu::MCP::EquivalentCommand):
  # quoting as a shell needs it, defaults left out where the command's own
  # default is the tool's, the notes for what the command line cannot do,
  # and the field on the tool's record. Whether each command gives the
  # tool's records is the law test's (equivalent_command_law_test.rb).
  class EquivalentCommandTest < Minitest::Test
    Builder = Nabu::MCP::EquivalentCommand

    def build(tool, args, payload = {})
      Builder.build(tool, args, payload)
    end

    # -- quoting ------------------------------------------------------------------

    def test_words_of_any_script_go_bare
      %w[arma ἀρετή בְּרֵאשִׁית 𒀭 水 urn:cts:greekLit:tlg0012.tlg001.perseus-grc2:1.1 lat:med
         domain=medicine bʰewgʰ].each do |word|
        assert_equal word, Builder.quote(word)
      end
    end

    def test_a_phrase_in_double_quotes_goes_inside_single_quotes
      assert_equal %q('"arma virumque"'), Builder.quote('"arma virumque"')
      assert_equal "nabu search '\"arma virumque\"' --limit 5",
                   build("nabu_search", { "query" => '"arma virumque"', "limit" => 5 }).command
    end

    def test_an_apostrophe_goes_in_double_quotes_unless_the_shell_would_read_them
      assert_equal %q("Rome's"), Builder.quote("Rome's")
      assert_equal %q('it'\''s $5'), Builder.quote("it's $5")
      assert_equal ["it's $5"], Shellwords.split(Builder.quote("it's $5"))
    end

    def test_shell_characters_are_quoted
      ["arma*", "a|b", "$x", "two words", "“curly”", "~home", "=x", "#tag", "a;b", ""].each do |word|
        quoted = Builder.quote(word)
        refute_equal word, quoted unless word.empty?
        assert_equal [word], Shellwords.split(quoted), "#{word.inspect} survives a shell"
      end
    end

    def test_a_negative_value_is_joined_to_its_switch
      line = build("nabu_concord", { "query" => "cano", "from" => -300, "to" => -100 }).command
      assert_equal "nabu concord cano --from=-300 --to=-100 --limit 10", line
    end

    def test_a_word_that_starts_with_a_dash_follows_a_double_dash
      assert_equal "nabu search --limit 10 -- -que", build("nabu_search", { "query" => "-que" }).command
    end

    # -- defaults -------------------------------------------------------------------

    def test_every_size_asked_is_written_and_a_tool_default_only_where_it_differs
      assert_equal "nabu search arma --lang lat --limit 20",
                   build("nabu_search", { "query" => "arma", "lang" => "lat", "limit" => 20 }).command
      assert_equal "nabu define ἀρετή --lang grc --limit 3",
                   build("nabu_define", { "lemma" => "ἀρετή", "lang" => "grc" }).command
      assert_equal "nabu concord arma --limit 50", build("nabu_concord", { "query" => "arma", "limit" => 99 }).command
      assert_equal "nabu concord arma --limit 10", build("nabu_concord", { "query" => "arma" }).command,
                   "the tool's own width is the command's: no --width"
      assert_equal "nabu concord arma --width 40 --limit 10",
                   build("nabu_concord", { "query" => "arma", "width" => 40 }).command
    end

    # A count prints no page, so it names no page size, asked or not.
    def test_a_count_names_no_page_size
      assert_equal "nabu search arma --tier all --count",
                   build("nabu_search", { "query" => "arma", "count" => true, "tier" => "all" }).command
      assert_equal "nabu search --lemma pietas --count",
                   build("nabu_search", { "lemma" => "pietas", "count" => true, "limit" => 20 }).command
    end

    def test_flags_and_facets_map_to_the_commands_switches
      line = build("nabu_search", { "lemma" => "λόγος", "fuzzy" => false, "by_work" => true,
                                    "facets" => { "domain" => "medicine", "genre" => "letter%" } }).command
      assert_equal "nabu search --lemma λόγος --facet domain=medicine --facet genre=letter% --by-work --limit 10", line
    end

    # -- per tool -------------------------------------------------------------------

    def test_show_names_the_translation_drawn_and_drops_the_window_beside_it
      payload = { "type" => "parallel", "right" => { "language" => "eng" } }
      line = build("nabu_show", { "urn" => "urn:x:1", "parallel" => true, "context" => 12 }, payload).command
      assert_equal "nabu show urn:x:1 --parallel", line,
                   "no language asked: the command's bare switch picks the same counterpart"
      asked = build("nabu_show", { "urn" => "urn:x:1", "parallel" => true, "parallel_lang" => "ita" }, payload)
      assert_equal "nabu show urn:x:1 --parallel ita", asked.command
      assert_equal "nabu show urn:x:1 --context 12", build("nabu_show", { "urn" => "urn:x:1", "context" => 12 }).command
    end

    def test_a_document_cut_short_names_the_line_cap
      payload = { "type" => "document", "passages" => [{}, {}], "note" => "showing 2 of 9 passages — use a range" }
      result = build("nabu_show", { "urn" => "urn:x", "max_passages" => 2 }, payload)
      assert_equal "nabu show urn:x --max-passages 2", result.command
      assert_nil result.note
      cut = { "type" => "document", "passages" => Array.new(50) { {} }, "note" => "showing 50 of 90 passages" }
      assert_equal "nabu show urn:x --max-passages 50", build("nabu_show", { "urn" => "urn:x" }, cut).command,
                   "the tool's own cap, written when it cut the answer"
      assert_equal "nabu show urn:x", build("nabu_show", { "urn" => "urn:x" }, { "passages" => [{}],
                                                                                 "note" => "1 passages" }).command
      parallel = build("nabu_show", { "urn" => "urn:x", "parallel" => true, "max_passages" => 3 })
      assert_equal "nabu show urn:x --max-passages 3 --parallel", parallel.command, "the bare switch stays last"
    end

    def test_char_reads_a_tone_as_its_digit_and_writes_a_reading_page
      assert_equal "nabu char qi4 --as han-reading",
                   build("nabu_char", { "query" => "qi", "as" => "han-reading", "tone" => 4 }).command
      assert_equal "nabu char 𒀭", build("nabu_char", { "query" => "𒀭", "as" => "any" }).command
      paged = { "kind" => "han-reading", "matches" => [{}], "total" => 3, "offset" => 1 }
      asked = build("nabu_char", { "query" => "qi", "as" => "han-reading", "limit" => 1, "offset" => 1 }, paged)
      assert_equal "nabu char qi --as han-reading --limit 1 --offset 1", asked.command
      assert_nil asked.note
      default = { "kind" => "han-reading", "matches" => Array.new(60) { {} }, "total" => 90, "offset" => 0 }
      assert_equal "nabu char qi --as han-reading --limit #{Nabu::MCP::Tools::CHAR_READING_PAGE}",
                   build("nabu_char", { "query" => "qi", "as" => "han-reading" }, default).command
      assert_match(/one tone/, build("nabu_char", { "query" => "ma", "tone" => 3 }).note)
    end

    def test_signs_reads_an_address_or_the_typed_lines
      assert_equal "nabu signs 'lugal-e {d}en-lil2-ra' --lang sux --dialect etcsl",
                   build("nabu_signs", { "text" => "lugal-e {d}en-lil2-ra", "lang" => "sux",
                                         "dialect" => "etcsl" }).command
      urn = build("nabu_signs", { "urn" => "urn:nabu:cdli:p469841" })
      assert_equal "nabu signs urn:nabu:cdli:p469841", urn.command
      assert_nil urn.note
      assert_match(/every line/, build("nabu_signs", { "text" => "a", "max_lines" => 5 }).note)
    end

    def test_concord_offset_and_etym_descent_are_written_as_options
      concord = build("nabu_concord", { "query" => "arma", "limit" => 25, "offset" => 25 })
      assert_equal "nabu concord arma --offset 25 --limit 25", concord.command
      assert_nil concord.note
      etym = build("nabu_etym", { "lemma" => "father", "lang" => "en", "expand" => "n3", "entry" => "urn:e" })
      assert_equal "nabu etym father --lang en --limit 3 --entry urn:e --expand n3", etym.command
      assert_nil etym.note
    end

    # "How many, by century" is the vocabulary command's table, with the
    # filters it composes with — never the concordance's first line.
    def test_the_table_by_century_is_the_vocabulary_command
      by_century = build("nabu_concord", { "query" => "στρατηγ*", "by_century" => true })
      assert_equal "nabu vocab 'στρατηγ*' --by-century", by_century.command
      assert_match(/prints the lines themselves with its concordance command/, by_century.note)
      filtered = build("nabu_concord", { "query" => "arma", "by_century" => true, "limit" => 1, "lang" => "lat",
                                         "century" => -1, "place" => "Rome", "tier" => "all" })
      assert_equal "nabu vocab arma --by-century --lang lat --century=-1 --place Rome --tier all", filtered.command
    end

    def test_notes_carry_no_switches_and_no_addresses
      notes = [
        build("nabu_concord", { "query" => "a", "by_century" => true }).note,
        build("nabu_char", { "query" => "qi", "tone" => 2 }).note,
        build("nabu_search", { "query" => "x", "offset" => 10, "total" => true }).note
      ]
      notes.each do |note|
        refute_nil note
        refute_match(/--|urn:/, note)
      end
    end

    # The search tool's sense desk is the command line's own sense command.
    def test_the_sense_desk_is_the_sense_command
      plain = build("nabu_search", { "sense" => "finger" })
      assert_equal "nabu sense finger", plain.command
      assert_nil plain.note
      full = build("nabu_search", { "sense" => "linear measure", "sense_gloss" => true, "source" => "dcs",
                                    "limit" => 5 })
      assert_equal "nabu sense 'linear measure' --gloss --source dcs --limit 5", full.command
      known = Nabu::CLI.all_commands.fetch("sense").options.values.map(&:switch_name)
      Nabu::MCP::EquivalentCommand::SENSE_SPEC[:options].each { |opt| assert_includes known, opt[:switch] }
    end

    def test_a_tool_without_a_command_line_has_no_builder
      assert_nil build("nabu_status", {})
    end

    # -- the record ---------------------------------------------------------------------

    def test_the_tools_record_carries_the_command
      catalog = Nabu::Store.connect("sqlite::memory:")
      Nabu::Store.migrate!(catalog)
      Nabu::Store.setup!(catalog)
      fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      source = catalog[:sources].insert(slug: "latin", name: "Latin", adapter_class: "X", license_class: "open")
      document = catalog[:documents].insert(source_id: source, urn: "urn:d:a", title: "a", language: "lat",
                                            content_sha256: "x", revision: 1, withdrawn: false)
      catalog[:passages].insert(document_id: document, urn: "urn:d:a:1", sequence: 0, language: "lat",
                                text: "arma virumque cano", text_normalized: "arma virumque cano",
                                annotations_json: "{}", content_sha_raw: "x", revision: 1, withdrawn: false)
      Nabu::Store::Indexer.rebuild!(catalog: catalog, fulltext: fulltext, alignments: nil)
      tools = Nabu::MCP::Tools.new(catalog: catalog, fulltext: fulltext)
      record = JSON.parse(tools.call("nabu_search", { "query" => "arma", "lang" => "lat" })[:content][0][:text])
      assert_equal "nabu search arma --lang lat --limit 10", record.fetch("command")
      refute record.key?("command_note")
      words = tools.call("nabu_show", { "urn" => "urn:d:nowhere" })[:content][0][:text]
      refute_match(/"command"/, words, "an answer in words carries no command")
    ensure
      fulltext&.disconnect
      catalog&.disconnect
    end
  end
end
