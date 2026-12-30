# frozen_string_literal: true

module Nabu
  module MCP
    # The command a reader could type for an answer the pages (and the
    # assistant tools) gave: `nabu <command> <word> --option value …`, built
    # from the arguments the tool ran with, so the line shown under an
    # answer is the command that gives the same records in the same order.
    #
    # One builder for every reading tool. Each tool's table maps its
    # arguments onto the command's real options (the Thor definitions under
    # lib/nabu/cli/). Every argument the request named is written; a size
    # the request left to the tool is written only where the tool's default
    # differs from the command's (the tool shows 10 hits, the command 20, so
    # the line says --limit 10; both draw 40 characters of context, so no
    # --width). An argument the
    # command line has no option for is left out of the line, and the
    # result's +note+ says in plain words what the command cannot do yet —
    # never a command that gives something else without saying so.
    #
    # Words are quoted the way a shell needs: a word of letters, marks and
    # digits in any script (ἀρετή, בְּרֵאשִׁית, 𒀭) and the plain punctuation
    # of addresses (urn:cts:…:1.1) goes bare; anything else is put in single
    # quotes, or in double quotes when it holds an apostrophe and nothing a
    # shell reads inside double quotes.
    #
    # The test law (test/mcp/equivalent_command_law_test.rb) runs every
    # line through the real command table against a fixture library and
    # compares the records with the tool's.
    class EquivalentCommand
      Result = Data.define(:command, :note)

      # A word a shell passes through unchanged when unquoted.
      BARE_WORD = %r{\A[\p{L}\p{M}\p{N}_@%+:,./-][\p{L}\p{M}\p{N}_@%+=:,./-]*\z}
      # What a shell still reads inside double quotes.
      DOUBLE_QUOTE_ACTIVE = /["$`\\!]/

      # Per option: the tool argument, the command's switch, the kind of
      # value (:value, :flag, :facets), and — for the page-size options —
      # the tool's default, the command's default and the tool's ceiling.
      def self.option(arg, switch = nil, kind: :value, tool_default: nil, cli_default: nil, max: nil)
        { arg: arg, switch: switch || "--#{arg.tr('_', '-')}", kind: kind, tool_default: tool_default,
          cli_default: cli_default, max: max }.freeze
      end
      private_class_method :option

      # The page-size defaults the commands print by (the Thor `default:`
      # of each --limit; the law test pins them against the command table).
      # const: mirrors the command's own default; the law test pins it.
      SEARCH_CLI_LIMIT = 20
      # const: mirrors the command's own default; the law test pins it.
      CONCORD_CLI_LIMIT = 20
      # const: mirrors the command's own default; the law test pins it.
      DEFINE_CLI_LIMIT = 5
      # const: mirrors the command's own default; the law test pins it.
      ETYM_CLI_LIMIT = 5
      # const: mirrors the command's own default; the law test pins it.
      CONCORD_CLI_WIDTH = 40
      # const: mirrors the command's own default; the law test pins it.
      SEARCH_CLI_WINDOW = 10
      # const: mirrors the command's own default; the law test pins it.
      COLLOCATES_CLI_LIMIT = 20
      # const: mirrors the command's own default; the law test pins it.
      KEYWORDS_CLI_LIMIT = 20
      # const: mirrors the command's own default; the law test pins it.
      LIST_CLI_LIMIT = 50
      # const: mirrors the command's own default; the law test pins it.
      FREQ_CLI_LIMIT = 30
      # const: mirrors the command's own default; the law test pins it.
      ENTITY_CLI_LIMIT = 20
      # const: mirrors the command's own default; the law test pins it.
      CLARIFY_CLI_LIMIT = 10
      # const: the entity tool's own page, as its handler clamps it.
      ENTITY_TOOL_LIMIT = 20
      # const: mirrors the command's own default; the law test pins it.
      VOCAB_CLI_LIMIT = 20
      # const: mirrors the command's own default; the law test pins it.
      KIND_CLI_LIMIT = 50

      # How the show tool's note words a cut answer (Tools#document_payload,
      # #range_payload, #parallel_payload).
      SHOW_CUT = /\Ashowing \d+ of \d+ passages|truncated at \d+|cut at \d+/

      # The show tool's line cap, as the builder clamps it.
      MAX_PASSAGES = option("max_passages", tool_default: Tools::SHOW_DEFAULT_MAX_PASSAGES,
                                            max: Tools::SHOW_MAX_PASSAGES_CAP)

      SPECS = {
        "nabu_search" => {
          command: "search", positional: "query",
          options: [
            option("similar_to", "--similar"), option("lemma"), option("morph"), option("tokens"), option("gloss"),
            option("near"),
            option("window", tool_default: SEARCH_CLI_WINDOW, cli_default: SEARCH_CLI_WINDOW),
            option("lang"), option("license"), option("source"), option("axis"), option("tier"), option("quality"),
            option("min_quality"), option("from"),
            option("to"), option("century"), option("date_basis"), option("place"), option("script"), option("kind"),
            option("facets", "--facet", kind: :facets), option("meter"), option("meter_pattern"),
            option("lect"), option("sort"),
            option("words", kind: :flag), option("fuzzy", kind: :flag), option("translations", kind: :flag),
            option("annotations", kind: :flag), option("betacode", kind: :flag), option("scan", kind: :flag),
            option("count", kind: :flag), option("by_work", kind: :flag),
            option("exact", kind: :flag), option("word", kind: :flag), option("gold_only", kind: :flag),
            option("loans"), option("within"), option("fold", kind: :flag),
            option("sign"), option("charset"), option("signset"), option("max_foreign"), option("min_chars"),
            option("radical"), option("strokes"), option("char_component"), option("gloss_lines", kind: :flag),
            option("limit", tool_default: Tools::SEARCH_DEFAULT_LIMIT, cli_default: SEARCH_CLI_LIMIT,
                            max: Tools::SEARCH_MAX_LIMIT)
          ]
        },
        "nabu_show" => {
          command: "show", positional: "urn",
          options: [option("context"), option("segmented", kind: :flag), option("senses", kind: :flag),
                    option("roots", kind: :flag)]
        },
        "nabu_define" => {
          command: "define", positional: "lemma",
          options: [
            option("lang"), option("lect"), option("dictionary"), option("facets", "--facet", kind: :facets),
            option("root"), option("scheme"), option("meaning"), option("attest", "--senses", kind: :flag),
            option("limit", tool_default: Tools::DEFINE_DEFAULT_LIMIT, cli_default: DEFINE_CLI_LIMIT,
                            max: Tools::DEFINE_MAX_LIMIT)
          ]
        },
        "nabu_char" => { command: "char", positional: "query", options: [option("descent", kind: :flag)] },
        "nabu_concord" => {
          command: "concord", positional: "query",
          options: [
            option("lemma"), option("lang"), option("license"), option("source"), option("axis"), option("tier"),
            option("quality"), option("min_quality"), option("from"), option("to"), option("century"),
            option("date_basis"), option("place"), option("script"),
            option("kind"), option("facets", "--facet", kind: :facets), option("lect"), option("sort"),
            option("loans"), option("fold", kind: :flag), option("sense"), option("sample"), option("seed"),
            option("offset"),
            option("width", tool_default: CONCORD_CLI_WIDTH, cli_default: CONCORD_CLI_WIDTH,
                            max: Tools::CONCORD_MAX_WIDTH),
            option("limit", tool_default: Tools::CONCORD_DEFAULT_LIMIT, cli_default: CONCORD_CLI_LIMIT,
                            max: Tools::CONCORD_MAX_LIMIT)
          ]
        },
        "nabu_collocates" => {
          command: "collocates", positional: "lemma",
          options: [option("lang"), option("with"), option("tier"), option("lemma_tier", "--tier"), option("window"),
                    option("left"), option("right"),
                    option("words", kind: :flag), option("measure"), option("source"), option("from"), option("to"),
                    option("century"), option("exact", kind: :flag), option("seed"), option("min"),
                    option("limit", tool_default: Tools::COLLOCATES_DEFAULT_LIMIT, cli_default: COLLOCATES_CLI_LIMIT,
                                    max: Tools::COLLOCATES_MAX_LIMIT)]
        },
        "nabu_keywords" => {
          command: "keywords", positional: nil,
          options: [option("lang"), option("century"), option("source"), option("against"), option("against_lang"),
                    option("against_source"), option("tier"), option("lemma_tier", "--tier"), option("min"),
                    option("min_ratio"),
                    option("all_words", kind: :flag), option("of", kind: :repeat),
                    option("against_of", kind: :repeat), option("measure"),
                    option("limit", tool_default: Tools::KEYWORDS_DEFAULT_LIMIT, cli_default: KEYWORDS_CLI_LIMIT,
                                    max: Tools::KEYWORDS_MAX_LIMIT)]
        },
        "nabu_freq" => {
          command: "freq", positional: "urn",
          options: [option("lang"), option("source"), option("lemma", kind: :flag), option("from"), option("to"),
                    option("century"), option("tier"), option("lemma_tier", "--tier"), option("seed"),
                    option("limit", tool_default: Tools::FREQ_DEFAULT_LIMIT, cli_default: FREQ_CLI_LIMIT,
                                    max: Tools::FREQ_MAX_LIMIT)]
        },
        "nabu_list" => {
          command: "list", positional: "source",
          options: [
            option("lang"), option("license"), option("from"), option("to"), option("century"),
            option("withdrawn", kind: :flag), option("prefix"), option("author"), option("loans"), option("tier"),
            option("offset"),
            option("limit", tool_default: Tools::LIST_DEFAULT_LIMIT, cli_default: LIST_CLI_LIMIT,
                            max: Tools::LIST_MAX_LIMIT)
          ]
        },
        "nabu_etym" => {
          command: "etym", positional: "lemma",
          options: [option("lang"),
                    option("limit", tool_default: Tools::ETYM_DEFAULT_LIMIT, cli_default: ETYM_CLI_LIMIT,
                                    max: Tools::ETYM_MAX_LIMIT),
                    option("entry"), option("expand")]
        },
        "nabu_lemma" => {
          command: "lemma", positional: "lemma",
          options: [option("language", "--lang"), option("earliest")]
        },
        "nabu_align" => {
          command: "align", positional: "ref",
          options: [option("renderings"), option("work"), option("base"),
                    option("witnesses", "--witness", kind: :list), option("collate", kind: :flag),
                    option("orthography", kind: :flag), option("long", kind: :flag)]
        },
        "nabu_cognates" => {
          command: "cognates", positional: "target",
          options: [option("work"), option("langs", kind: :list), option("all", kind: :flag), option("lect")]
        },
        "nabu_place" => { command: "place", positional: "query", options: [] },
        "nabu_signs" => { command: "signs", positional: "text", options: [option("lang"), option("dialect")] },
        "nabu_entity" => {
          command: "entity", positional: "name",
          options: [option("source"), option("also", kind: :words),
                    option("limit", tool_default: ENTITY_TOOL_LIMIT, cli_default: ENTITY_CLI_LIMIT,
                                    max: Tools::ENTITY_LIMIT_MAX)]
        },
        "nabu_language" => {
          command: "language", positional: "code",
          options: [option("list", kind: :flag), option("curve", kind: :flag), option("mixing", kind: :flag)]
        },
        "nabu_vocab" => {
          command: "vocab", positional: "urn",
          options: [option("by_century", kind: :flag), option("lang"), option("license"), option("from"),
                    option("to"), option("century"), option("place"), option("tier"),
                    option("chars", kind: :flag), option("coverage"),
                    option("limit", tool_default: VOCAB_CLI_LIMIT, cli_default: VOCAB_CLI_LIMIT,
                                    max: Tools::VOCAB_MAX_LIMIT)]
        },
        "nabu_person" => { command: "person", positional: "name", options: [] },
        "nabu_kind" => {
          command: "kind", positional: nil,
          options: [option("class"), option("unmapped", kind: :flag), option("uncovered", kind: :flag),
                    option("limit", tool_default: Tools::KIND_DEFAULT_LIMIT, cli_default: KIND_CLI_LIMIT,
                                    max: Tools::KIND_MAX_LIMIT)]
        },
        "nabu_clarify" => {
          command: "clarify", positional: "query",
          options: [option("limit", tool_default: Tools::CLARIFY_DEFAULT_LIMIT, cli_default: CLARIFY_CLI_LIMIT,
                                    max: Tools::CLARIFY_MAX_LIMIT)]
        }
      }.freeze

      # The search tool's sense desk is its own command, `nabu sense TERM`
      # (its --gloss, --source and --limit; both list 20 passages).
      SENSE_SPEC = {
        command: "sense", positional: "sense",
        options: [option("sense_gloss", "--gloss", kind: :flag), option("source"),
                  option("limit", tool_default: Query::Senses::DEFAULT_LIMIT,
                                  cli_default: Query::Senses::DEFAULT_LIMIT, max: Tools::SEARCH_MAX_LIMIT)]
      }.freeze

      # The tools a command line is built for.
      def self.tools
        SPECS.keys
      end

      # +tool+: the tool's name; +arguments+: the string-keyed arguments it
      # ran with (already accepted by the tool); +payload+: the record it
      # answered (a Hash), read where the answer itself settles the line
      # (the language a translation was drawn in, a reading list's pages).
      # nil for a tool with no command.
      def self.build(tool, arguments, payload = {})
        spec = SPECS[tool] or return nil
        arguments ||= {}
        return new(SENSE_SPEC, arguments, payload || {}).result("nabu_sense") if sense_desk?(tool, arguments)
        return century_table(arguments, payload || {}) if century_table?(tool, arguments)

        new(spec, arguments, payload || {}).result(tool)
      end

      # The concordance's table by century is the vocabulary command's:
      # `nabu vocab --by-century WORD` with the filters it composes with
      # (the arguments the tool accepts beside by_century), never the
      # concordance's lines.
      # const: the vocab command's filter arguments — code, not a corpus census
      CENTURY_TABLE_ARGS = %w[query lang license from to century place tier].freeze

      def self.century_table?(tool, arguments)
        tool == "nabu_concord" && arguments.transform_keys(&:to_s)["by_century"] == true
      end

      def self.century_table(arguments, payload)
        args = arguments.transform_keys(&:to_s).slice(*CENTURY_TABLE_ARGS).merge("by_century" => true)
        table = new(SPECS.fetch("nabu_vocab"), args, payload).result("nabu_vocab")
        lines = "The command line prints the lines themselves with its concordance command; this command gives " \
                "the table by century."
        Result.new(command: table.command, note: [table.note, lines].compact.join(" "))
      end
      private_class_method :century_table

      def self.sense_desk?(tool, arguments)
        tool == "nabu_search" && !(arguments["sense"] || arguments[:sense]).nil?
      end

      # A word as a shell needs it.
      def self.quote(word)
        word = word.to_s
        return "''" if word.empty?
        return word if word.match?(BARE_WORD)
        return "'#{word}'" unless word.include?("'")
        return "\"#{word}\"" unless word.match?(DOUBLE_QUOTE_ACTIVE)

        "'#{word.gsub("'") { "'\\''" }}'"
      end

      def initialize(spec, arguments, payload)
        @spec = spec
        @args = arguments.transform_keys(&:to_s)
        @payload = payload
        @notes = []
      end

      def result(tool)
        positional = text(@args[@spec[:positional]])
        options = @spec[:options].flat_map { |opt| words_for(opt) }
        positional, options = send(:"refine_#{tool.delete_prefix('nabu_')}", positional, options)
        Result.new(command: line(positional, options), note: (@notes.join(" ") unless @notes.empty?))
      end

      private

      # -- the line -------------------------------------------------------------

      # The command, its word, then its options; a word that starts with a
      # dash goes last, after `--`, so it is never read as an option. A
      # bare switch whose value is optional (show's --parallel) goes last
      # too, so it never takes the next word as its value.
      def line(positional, options)
        trailing, leading = options.partition { |words| words == ["--parallel"] }
        words = ["nabu", @spec[:command]]
        if positional&.start_with?("-")
          words.concat(leading.flatten, trailing.flatten, ["--", self.class.quote(positional)])
        else
          words << self.class.quote(positional) if positional
          words.concat(leading.flatten, trailing.flatten)
        end
        words.join(" ")
      end

      def words_for(opt)
        value = @args[opt[:arg]]
        case opt[:kind]
        when :flag then value == true ? [[opt[:switch]]] : []
        when :facets then facet_words(opt[:switch], value)
        when :list then list_words(opt[:switch], value)
        when :words then several_words(opt[:switch], value)
        when :repeat then Array(value).filter_map { |one| text(one) }.map { |one| switch(opt[:switch], one) }
        else
          # A size the request named is always written (the reader sees
          # every field asked as its option); one it left to the tool is
          # written only where the tool's default is not the command's.
          given = @args.key?(opt[:arg]) && !value.nil?
          value = sized(opt, value)
          return [] if value.nil? || (!given && value == opt[:cli_default])

          [switch(opt[:switch], value)]
        end
      end

      # A page-size value as the tool clamps it: absent or not a whole
      # number = the tool's default, else held within 1..max.
      def sized(opt, value)
        return value.is_a?(String) ? text(value) : value if opt[:tool_default].nil? && opt[:max].nil?
        return opt[:tool_default] unless value.is_a?(Integer)

        opt[:max] ? value.clamp(1, opt[:max]) : value
      end

      def facet_words(switch, facets)
        return [] unless facets.is_a?(Hash)

        facets.map { |name, pattern| switch(switch, "#{name.to_s.strip}=#{pattern.to_s.strip}") }
      end

      # A list argument as the command takes it: one switch, the values
      # comma-joined (--langs got,chu).
      def list_words(switch, values)
        values = Array(values).map { |value| text(value) }.compact
        values.empty? ? [] : [switch(switch, values.join(","))]
      end

      # A list the command takes as separate words after one switch (entity
      # --also croesus κροισος), each quoted as a shell needs.
      def several_words(switch, values)
        values = Array(values).map { |value| text(value) }.compact
        values.empty? ? [] : [[switch, *values.map { |value| self.class.quote(value) }]]
      end

      # [--switch, value]; a value that starts with a dash is joined with
      # `=` so it is never read as a switch (--from=-300).
      def switch(name, value)
        value = value.to_s
        value.start_with?("-") ? ["#{name}=#{self.class.quote(value)}"] : [name, self.class.quote(value)]
      end

      def text(value)
        return nil if value.nil?
        return value.to_s unless value.is_a?(String)

        stripped = value.strip
        stripped.empty? ? nil : stripped
      end

      def note(sentence)
        @notes << sentence
      end

      # -- per tool -------------------------------------------------------------

      def refine_search(positional, options)
        offset = @args["offset"]
        if offset.is_a?(Integer) && offset.positive?
          note("The command line prints its hits from the first; this page starts at hit #{offset + 1}.")
        end
        if @args["total"] == true
          note("The command line gives the total when the same search is counted, not beside its hits.")
        end
        # A count prints no page: no page size, asked or not.
        options = options.reject { |words| words.first == "--limit" } if @args["count"] == true
        [positional, options]
      end

      # The translation beside the passage: a language the request named is
      # written; none named, the bare switch, which picks the same
      # counterpart the tool does (the law test holds them together).
      def refine_show(positional, options)
        # The line cap: written when the request named it or the answer
        # was cut by the tool's own default (the command prints every
        # line unless told to stop).
        if @args["max_passages"].is_a?(Integer) || shown_cut
          cap = sized(MAX_PASSAGES, @args["max_passages"])
          options += [switch("--max-passages", cap)]
        end
        if @args["parallel"] == true
          # The window around a passage is not drawn beside a translation.
          options = options.reject { |words| words.first == "--context" }
          language = text(@args["parallel_lang"])
          options += [language ? ["--parallel", self.class.quote(language)] : ["--parallel"]]
        end
        [positional, options]
      end

      # The lines shown when the answer was cut short of the whole (the
      # tool's own note says so), else nil.
      def shown_cut
        lines = @payload["passages"] || @payload["rows"]
        return nil unless lines.is_a?(Array) && @payload["note"].to_s.match?(SHOW_CUT)

        lines.size
      end

      def refine_define(positional, options)
        [positional, options]
      end

      # The sign lens (--as); a tone keeps one tone of a Han reading, which
      # the command reads as the tone digit on the word (qi4). A reading
      # list longer than its page: the command prints every character.
      def refine_char(positional, options)
        as = text(@args["as"])
        options += [switch("--as", as)] if as && as != "any"
        tone = @args["tone"]
        if tone.is_a?(Integer)
          if %w[han-reading reading].include?(as) && positional && !positional.match?(/\d\z/)
            positional = "#{positional}#{tone}"
          else
            note("The command line keeps one tone only when the word is read as a Han reading.")
          end
        end
        [positional, options + reading_page_words]
      end

      # A reading list's page: the size written when the request named it
      # or the tool paged the list (the command lists all by default), the
      # offset when it is past the first.
      def reading_page_words
        limit = @args["limit"]
        offset = @args["offset"]
        words = []
        if limit.is_a?(Integer) || reading_paged?
          words << switch("--limit", limit.is_a?(Integer) ? limit : Tools::CHAR_READING_PAGE)
        end
        words << switch("--offset", offset) if offset.is_a?(Integer) && offset.positive?
        words
      end

      def reading_paged?
        lists = [@payload, *Array(@payload["groups"]).map { |group| group.is_a?(Hash) ? group["answer"] : nil }]
        lists.compact.any? do |list|
          next false unless list["kind"] == "han-reading" && list["matches"].is_a?(Array)

          list["offset"].to_i.positive? || list["total"].to_i > list["matches"].size
        end
      end

      # (The table by century is built as the vocabulary command's line:
      # .century_table.)
      def refine_concord(positional, options) = [positional, options]

      # The enumeration: a documents page names --documents (a source's
      # bare card is another answer); authors and works their own flag.
      def refine_list(positional, options)
        browse = text(@args["browse"]) || (text(@args["author"]) && "works") || (text(@args["loans"]) && "loans") ||
                 "documents"
        # The census and a source's card are whole answers: no page size.
        return [positional, options.reject { |words| %w[--limit --offset].include?(words.first) }] if browse == "card"

        if browse == "sources"
          note("The command line groups its map of sources under the same headings with each source's " \
               "description; this command prints the counts, one source to a line.")
          return [positional, options.select { |words| words.first == "--tier" }]
        end
        return [nil, [["--by-date"]]] if browse == "by_date"

        options = options.reject { |words| words.first == "--offset" } if %w[entries collections loans].include?(browse)
        coded = options.any? { |words| words.first == "--loans" }
        options = options.reject { |words| words.first == "--limit" } if browse == "collections" ||
                                                                         (browse == "loans" && !coded)
        return [positional, coded ? options : [["--loans"], *options]] if browse == "loans"

        [positional, [["--#{browse}"], *options]]
      end

      def refine_place(positional, options) = [positional, options]

      # The sign desk reads an address or the typed lines in its one
      # argument; the command prints every line, so a line cap is said.
      def refine_signs(positional, options)
        if @args["max_lines"].is_a?(Integer)
          note("The command line reads every line of the text; it has no cap on the lines it prints.")
        end
        [text(@args["urn"]) || positional, options]
      end

      def refine_entity(positional, options) = [positional, options]

      def refine_language(positional, options) = [positional, options]

      def refine_clarify(positional, options) = [positional, options]

      # The dated library by century: the command reads its word as the
      # query to plot, and takes no size there.
      def refine_vocab(positional, options)
        return [positional, options] unless @args["by_century"] == true

        [text(@args["query"]), options.reject { |words| words.first == "--limit" }]
      end

      # The cards shown: the tool shows a page of homonyms, the command
      # every one.
      def refine_person(positional, options)
        shown = Array(@payload["cards"]).size
        note("The command line prints every card; the page shows the first #{shown}.") if
          @payload["total"].to_i > shown
        [positional, options]
      end

      # The census is the command's word; the unmapped list is printed
      # whole, so a size is written for the uncovered list alone.
      def refine_kind(_positional, options)
        options = options.reject { |words| words.first == "--limit" } unless @args["uncovered"] == true
        shown = Array(@payload["rows"]).size
        if @args["unmapped"] == true && @payload["total"].to_i > shown
          note("The command line prints every unmapped value; the page shows the first #{shown}.")
        end
        ["census", options]
      end

      def refine_collocates(positional, options) = [positional, options]

      def refine_keywords(positional, options) = [positional, options]

      def refine_freq(positional, options) = [positional, options]

      def refine_align(positional, options) = [positional, options]

      # The groups shown: the tool shows a page of them, the command line
      # every one up to its own ceiling.
      def refine_cognates(positional, options)
        shown = Array(@payload["groups"]).size
        if @payload["total"].to_i > shown
          note("The command line prints every verse and root found, up to #{Query::Cognates::MAX_GROUPS} at " \
               "once; the page shows the first #{shown}.")
        end
        [positional, options]
      end

      def refine_etym(positional, options) = [positional, options]

      def refine_sense(positional, options) = [positional, options]

      def refine_lemma(positional, options)
        if @args["earliest"]
          note("The command line prints the earliest passages instead of the curve, not beside it; " \
               "the same without the count prints the curve.")
        end
        [positional, options]
      end
    end
  end
end
