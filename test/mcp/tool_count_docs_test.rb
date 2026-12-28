# frozen_string_literal: true

require "test_helper"

module MCP
  # The assistant's tool count is written out in words in the command's
  # help and in the documentation, and drifted once already (the help and
  # the library page said thirteen after a fourteenth tool shipped). Every
  # such place is read here against the registry itself, and the help and
  # the library page must name every registered tool.
  class ToolCountDocsTest < Minitest::Test
    ROOT = File.expand_path("../..", __dir__)
    WORDS = %w[zero one two three four five six seven eight nine ten eleven twelve thirteen fourteen
               fifteen sixteen seventeen eighteen nineteen twenty twenty-one].freeze

    def tools = Nabu::MCP::Tools::TOOLS.keys
    def count_word = WORDS.fetch(tools.size)

    # [file, pattern capturing the count word] — every live statement of
    # the count (dated history, such as news posts, is left as written).
    PLACES = [
      ["docs/mcp.md", /It exposes ([\w-]+) tools/],
      ["docs/mcp.md", /^## 2\. The ([\w-]+) tools$/],
      ["docs/README.md", /the ([\w-]+) tools, the restricted-source stance/],
      ["README.md", /The read-only MCP server — ([\w-]+) tools/],
      ["docs/library.md", /\*\*MCP server\*\* \(\*\*([\w-]+) read-only tools\*\*/],
      ["docs/architecture.md", %r{under `mcp/tools/`\): ([\w-]+) read-only tools}]
    ].freeze

    def test_every_written_count_is_the_registrys
      PLACES.each do |file, pattern|
        text = File.read(File.join(ROOT, file))
        word = text[pattern, 1]
        refute_nil word, "#{file}: the count sentence #{pattern.inspect} is gone — update PLACES"
        assert_equal count_word, word.downcase, "#{file} states the tool count"
      end
    end

    def help_text
      Nabu::CLI.commands.fetch("mcp").long_description
    end

    def test_the_help_states_the_count_and_names_every_tool
      assert_match(/exposing #{count_word}\s+tools/, help_text)
      tools.each { |name| assert_includes help_text, name, "nabu help mcp names #{name}" }
    end

    def test_the_library_page_names_every_tool
      text = File.read(File.join(ROOT, "docs/library.md"))
      entry = text[/\*\*MCP server\*\* \(.*?— see/m]
      refute_nil entry
      tools.each { |name| assert_includes entry, "`#{name}`", "docs/library.md names #{name}" }
    end
  end
end
