# frozen_string_literal: true

require "ripper"
require "test_helper"

module MCP
  # The words the tool layer hands out. A note can reach a reader through
  # the page as well as an assistant, so it carries no development-phase
  # code, no talk of the protocol or of frozen contracts, and no tool name;
  # a tool's description (for assistants) may name tools but carries no
  # phase code either.
  class ToolsWordingTest < Minitest::Test
    PHASE_CODE = /\bP\d+(?:-\d+)?\b/
    TOOLS = Nabu::MCP::Tools

    def constants_ending(suffix)
      TOOLS.constants.select { |name| name.to_s.end_with?(suffix) }
                     .to_h { |name| [name, TOOLS.const_get(name)] }
                     .select { |_, value| value.is_a?(String) }
    end

    def schema_descriptions(node, out = [])
      case node
      when Hash
        node.each do |key, value|
          out << value if key.to_s == "description" && value.is_a?(String)
          schema_descriptions(value, out)
        end
      when Array then node.each { |value| schema_descriptions(value, out) }
      end
      out
    end

    def test_the_tool_layer_has_notes_to_check
      assert_operator constants_ending("_NOTE").size, :>=, 15
    end

    def test_no_note_carries_a_phase_code_or_internal_wording
      constants_ending("_NOTE").each do |name, text|
        refute_match PHASE_CODE, text, "#{name} carries a phase code"
        refute_match(/\bMCP\b/, text, "#{name} names the protocol")
        refute_match(/contract/i, text, "#{name} talks of contracts")
        refute_match(/\bnabu_[a-z]+/, text, "#{name} names a tool")
        refute_match(/the owner/, text, "#{name} speaks of the reader in the third person")
      end
    end

    # -- no command-line flags in what a page shows ---------------------------
    #
    # A page prints a tool's note or error as it stands; a flag there
    # ("try --parallel xct") is an instruction the reader of a page cannot
    # follow. Descriptions (for assistants) may cite the command line's
    # flags; notes, lane notes, hints and errors may not.

    FLAG = /(?<![\w-])--[a-z]/

    # The tools the pages call (Nabu::UI::App::ENDPOINTS) and the shared
    # partials they answer through.
    PAGE_TOOL_FILES = %w[tools.rb tools/show.rb tools/search.rb tools/define.rb tools/char.rb
                         tools/concord.rb tools/labels.rb tools/list.rb tools/clarify.rb].freeze

    # The query files whose refusals a page tool passes on verbatim
    # (tool_error(e.message)) on the paths the pages take.
    PAGE_QUERY_FILES = %w[query/parallel.rb query/folio_parallel.rb query/range.rb].freeze

    def lib(path) = File.expand_path("../../lib/nabu/#{'mcp/' unless path.start_with?('query')}#{path}", __dir__)

    def string_contents(node, out = [])
      return out unless node.is_a?(Array)

      out << node[1] if node[0] == :@tstring_content
      node.each { |child| string_contents(child, out) }
      out
    end

    # [line, text] for every literal handed to note(…) / tool_error(…), to
    # a `…note:` / `…error:` / `…hint:` key, or (+raises+) to `raise`.
    def reader_texts(node, raises: false, out: [])
      return out unless node.is_a?(Array)

      name, line = reader_call(node, raises)
      out << [line, string_contents(node.last).join] if name
      node.each { |child| reader_texts(child, raises: raises, out: out) }
      out
    end

    def reader_call(node, raises)
      callee = case node[0]
               when :method_add_arg then node[1].is_a?(Array) && node[1][0] == :fcall ? node[1][1] : nil
               when :command then node[1]
               when :assoc_new then node[1].is_a?(Array) && node[1][0] == :@label ? node[1] : nil
               end
      return nil unless callee.is_a?(Array)

      wanted = callee[0] == :@label ? callee[1].match?(/(?:\A|_)(?:note|error|hint)s?:\z/) : false
      wanted ||= callee[0] == :@ident && %w[note tool_error].include?(callee[1])
      wanted ||= raises && callee[0] == :@ident && callee[1] == "raise"
      wanted ? [callee[1], callee[2][0]] : nil
    end

    def test_no_note_constant_carries_a_flag
      constants_ending("_NOTE").merge(constants_ending("_LANE")).each do |name, text|
        refute_match FLAG, text, "#{name} carries a command-line flag"
      end
    end

    def test_no_note_or_error_a_page_tool_returns_carries_a_flag
      PAGE_TOOL_FILES.each do |path|
        texts = reader_texts(Ripper.sexp(File.read(lib(path))))
        texts.each { |line, text| refute_match FLAG, text, "#{path}:#{line} hands a page a flag: #{text[0, 100]}" }
      end
    end

    def test_no_refusal_on_the_parallel_path_carries_a_flag_or_an_address
      PAGE_QUERY_FILES.each do |path|
        reader_texts(Ripper.sexp(File.read(lib(path))), raises: true).each do |line, text|
          refute_match FLAG, text, "#{path}:#{line} refuses with a flag: #{text[0, 100]}"
        end
      end
    end

    # The tools no page calls answer an assistant, whose reader reads the
    # note or error too: the same rule holds for every tool file.
    def test_no_note_or_error_any_tool_returns_carries_a_flag
      Dir[File.expand_path("../../lib/nabu/mcp/tools/*.rb", __dir__)].each do |file|
        reader_texts(Ripper.sexp(File.read(file))).each do |line, text|
          refute_match FLAG, text, "tools/#{File.basename(file)}:#{line} hands its reader a flag: #{text[0, 100]}"
        end
      end
    end

    # A page prints a tool's note as it stands, so a note names another
    # tool by what it does ("a search", "the reference normalizer"), never
    # by its internal name.
    def test_no_note_or_error_any_tool_returns_names_a_tool
      files = Dir[File.expand_path("../../lib/nabu/mcp/tools/*.rb", __dir__)] + [lib("tools.rb")]
      files.each do |file|
        reader_texts(Ripper.sexp(File.read(file))).each do |line, text|
          refute_match(/nabu_[a-z]/, text, "#{File.basename(file)}:#{line} names a tool: #{text[0, 100]}")
        end
      end
      constants_ending("_HINT").each { |name, text| refute_match(/nabu_[a-z]/, text, "#{name} names a tool") }
    end

    # The query files whose refusals those tools pass on verbatim.
    TOOL_QUERY_FILES = %w[query/align.rb query/cognates.rb query/collation.rb query/list.rb query/graded.rb
                          query/sign_graded.rb query/morph_facets.rb query/meaning_lookup.rb].freeze

    def test_no_refusal_a_tool_passes_on_carries_a_flag
      TOOL_QUERY_FILES.each do |path|
        reader_texts(Ripper.sexp(File.read(lib(path))), raises: true).each do |line, text|
          refute_match FLAG, text, "#{path}:#{line} refuses with a flag: #{text[0, 100]}"
        end
      end
    end

    # The scan above must see the shapes it guards, or it guards nothing.
    def test_the_scan_finds_the_notes_it_guards
      texts = reader_texts(Ripper.sexp(File.read(lib("tools/show.rb")))).map(&:last)
      assert(texts.any? { |text| text.include?("is held in the library") }, "note(…) literals")
      assert(texts.any? { |text| text.include?("give a passage urn") }, "…_note: literals")
      raised = reader_texts(Ripper.sexp(File.read(lib("query/folio_parallel.rb"))), raises: true).map(&:last)
      assert(raised.any? { |text| text.include?("is paired with its") }, "raise literals")
    end

    def test_no_tool_description_carries_a_phase_code
      TOOLS.new(catalog: nil, fulltext: nil).definitions.each do |definition|
        texts = [definition.fetch(:description)] + schema_descriptions(definition.fetch(:inputSchema))
        texts.each { |text| refute_match PHASE_CODE, text, "#{definition[:name]}: #{text[0, 80]}" }
      end
    end
  end
end
