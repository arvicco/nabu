# frozen_string_literal: true

require "json"
require "rbconfig"
require "shellwords"

require_relative "../errors"
require_relative "../shell"
require_relative "../saved_set_shelf"
require_relative "../query/saved_set"
require_relative "../query/vocab"
require_relative "../query/formulas"
require_relative "../query/notes"
require_relative "../query/scope"
require_relative "../query/range"
require_relative "../store/indexer"
require_relative "../mcp/tools"
require_relative "../mcp/equivalent_command"

module Nabu
  module UI
    # The answers of `nabu server`'s Vocabulary and Saved sets screens that
    # no assistant tool gives (architecture §9a): each one a read of an
    # existing query class, shaped as a tool's answer (a JSON record, or a
    # note in words) so UI::App wraps it like any other.
    #
    # - vocab — a text's vocabulary (Query::Vocab, `nabu vocab URN`);
    # - formulas — the repeated word runs of a slice (Query::Formulas,
    #   `nabu formulas SCOPE`), up to +formulas_max_passages+ passages: a
    #   larger slice is left to the command line, said with its size;
    # - notes — the reader's own notes (Query::Notes, `nabu note --list`);
    # - sets — the saved result sets (SavedSetShelf, `nabu rerun --list`);
    # - set_save — the command the page showed for a search, concordance or
    #   lemma answer, run as `nabu … --save NAME`: the set is written by
    #   the command line itself, through its one gateway, so it holds what
    #   that command prints, as a set saved in a terminal does;
    # - set_rerun — `nabu rerun NAME`, its report line by line.
    #
    # Withheld as everywhere on the pages: a text, a slice or a note whose
    # document carries a held-out licence class (MCP::Tools::
    # EXCLUDED_LICENSE_CLASSES) is named, never shown.
    #
    # Thread safety: the reads run one at a time behind the desk's own
    # lock, on handles of their own; a save or a rerun runs the command line
    # in a process of its own, one at a time behind a second lock, so the
    # other screens keep answering while it runs.
    class Desk
      InvalidArguments = MCP::Tools::InvalidArguments

      # const: each route and the arguments a page may send it.
      ENDPOINTS = {
        "vocab" => %w[urn limit],
        "formulas" => %w[scope lang gram_size min_count limit],
        "notes" => %w[topic limit],
        "sets" => [],
        "set_save" => %w[name screen args],
        "set_rerun" => %w[name]
      }.freeze

      # const: the routes that start the command line.
      RUNS = %w[set_save set_rerun].freeze

      # const: the screens a set is saved from, their tools and the
      # arguments of a page's request the command line takes.
      SAVE_SCREENS = {
        "search" => ["nabu_search", %w[query lemma lang source tier quality from to century place limit count]],
        "concord" => ["nabu_concord", %w[query lemma lang source tier quality from to century sort limit offset]],
        "lemma" => ["nabu_lemma", %w[lemma language earliest]]
      }.freeze

      # const: what a page sends that only the page uses — the search
      # page's total beside its hits and its later pages; the command line
      # saves its own first page.
      PAGE_ONLY = { "search" => %w[total offset] }.freeze

      # const: the largest slice the page mines for formulas — a speed
      # choice for a screen (about 0.2 s per 200,000 words); the command
      # line mines any slice.
      FORMULAS_MAX_PASSAGES = 300_000

      # const: page sizes, as the commands' own defaults and a ceiling for a page.
      VOCAB_MAX_LIMIT = 200
      NOTES_MAX_LIMIT = 200
      FORMULAS_MAX_LIMIT = 100

      NABU = File.expand_path("../../../bin/nabu", __dir__)

      # A document's licence class (its own override, else its source's).
      LICENSE = Sequel.function(:coalesce, Sequel[:documents][:license_override], Sequel[:sources][:license_class])

      NO_LIBRARY = "This library holds nothing yet: run nabu sync or nabu rebuild first."

      # +catalog+, +fulltext+: read handles, or procs answering one (the
      # server's lazy read-only openers). +sets_dir+: the saved sets' folder
      # (SavedSetShelf.dir). +runner+: runs the command line with an argv
      # (after `nabu`) and returns what it printed, raising Shell::Error.
      def initialize(catalog:, fulltext:, sets_dir:, runner: nil, formulas_max_passages: FORMULAS_MAX_PASSAGES)
        @catalog = catalog
        @fulltext = fulltext
        @shelf = SavedSetShelf.new(dir: sets_dir)
        @runner = runner || ->(argv) { Shell.run(RbConfig.ruby, NABU, *argv) }
        @formulas_max = formulas_max_passages
        @read_lock = Mutex.new
        @sets_lock = Mutex.new
      end

      def call(name, arguments)
        arguments = (arguments || {}).transform_keys(&:to_s)
        case name
        when "set_save" then @sets_lock.synchronize { save_set(arguments) }
        when "set_rerun" then @sets_lock.synchronize { rerun_set(arguments) }
        when "sets" then sets
        else @read_lock.synchronize { send(name.to_sym, arguments) }
        end
      end

      private

      # -- a text's vocabulary ---------------------------------------------------------

      def vocab(args)
        urn = word(args, "urn") or raise InvalidArguments, "give the address of a document, a passage or a range"
        limit = size(args, "limit", default: Query::Vocab::DEFAULT_LIMIT, max: VOCAB_MAX_LIMIT)
        catalog = handle(@catalog) or return note(NO_LIBRARY)
        fulltext = handle(@fulltext)
        unless fulltext&.table_exists?(Store::Indexer::LEMMA_TABLE)
          return note("This library has no lemma index yet; it comes with the next rebuild.")
        end

        held = withheld_class(catalog, urn)
        return note(withheld_note(urn, held)) if held

        profile = Query::Vocab.new(catalog: catalog, fulltext: fulltext).run(urn, limit: limit)
        json(vocab_record(profile, limit).merge(command: line("vocab", urn, limit_words(limit, Query::Vocab))))
      rescue Query::Vocab::NotFound, Query::Range::Error => e
        note(e.message)
      end

      def vocab_record(profile, limit)
        { urn: profile.urn, title: profile.title, language: profile.language, kind: profile.kind.to_s,
          passages: profile.passages, annotated_passages: profile.annotated_passages,
          total_tokens: profile.total_tokens, distinct_lemmas: profile.distinct_lemmas,
          lemma_tier: profile.lemma_tier, unit: profile.unit.to_s,
          distinctive: profile.distinctive.map do |entry|
            { lemma: entry.lemma, here: entry.doc_count, library: entry.corpus_freq, score: entry.score.round(2) }
          end,
          hapax: profile.hapax.first(limit), hapax_count: profile.hapax_count,
          gold_languages: Array(profile.gold_languages).map { |language, count| { language: language, count: count } } }
      end

      # -- formulas -----------------------------------------------------------------

      def formulas(args)
        scope = word(args, "scope") or raise InvalidArguments, "give a source or the start of an address"
        lang = word(args, "lang")
        gram = size(args, "gram_size", default: Query::Formulas::DEFAULT_GRAM_SIZE, max: 99)
        unless Query::Formulas::GRAM_SIZE_RANGE.cover?(gram)
          raise InvalidArguments, "a formula is 2 to 8 words long (got #{gram})"
        end

        min = size(args, "min_count", default: Query::Formulas::DEFAULT_MIN_COUNT, max: 1_000_000)
        limit = size(args, "limit", default: Query::Formulas::DEFAULT_LIMIT, max: FORMULAS_MAX_LIMIT)
        catalog = handle(@catalog) or return note(NO_LIBRARY)
        command = line("formulas", scope, formulas_words(lang, gram, min, limit))
        slice = SliceDocuments.new(catalog)
        return note("Nothing is held under #{scope}.") unless slice.documents(scope).any?
        return note(withheld_slice_note(scope)) if slice.withheld?(scope)

        passages = slice.passage_count(scope)
        return note(too_large_note(scope, passages, command)) if passages > @formulas_max

        result = Query::Formulas.new(catalog: catalog).run(scope, gram_size: gram, min_count: min, lang: lang,
                                                                  limit: limit, one_per_work: true)
        json(scope: scope, lang: lang, gram_size: gram, min_count: min, passages: result.passage_count,
             words: result.token_count, recurring: result.recurring_count,
             copies_left_out: result.copies_left_out.size,
             formulas: result.formulas.map { |f| { gram: f.gram, count: f.count, loci: f.loci } },
             command: command)
      end

      def formulas_words(lang, gram, min, limit)
        words = []
        words << ["--lang", lang] if lang
        words << ["--min-count", min] unless min == Query::Formulas::DEFAULT_MIN_COUNT
        words << ["--gram-size", gram] unless gram == Query::Formulas::DEFAULT_GRAM_SIZE
        words + limit_words(limit, Query::Formulas)
      end

      def too_large_note(scope, passages, command)
        "#{scope} holds #{passages} passages, more than this page mines at once (#{@formulas_max}). " \
          "Name a smaller part (a work, by the start of its address), or run it at the command line: #{command}"
      end

      # The documents of a slice by the formulas' own scope grammar
      # (Query::Scope: a source slug, else the start of a document address).
      class SliceDocuments
        include Query::Scope

        def initialize(catalog)
          @catalog = catalog
        end

        def documents(scope)
          dataset = if source_slug?(scope)
                      @catalog[:documents].where(source_id: @catalog[:sources].where(slug: scope).select(:id))
                    else
                      @catalog[:documents].where(prefix_match(scope))
                    end
          dataset.where(withdrawn: false)
        end

        def withheld?(scope)
          documents(scope).join(:sources, id: Sequel[:documents][:source_id])
                          .where(Desk::LICENSE => MCP::Tools::EXCLUDED_LICENSE_CLASSES).any?
        end

        def passage_count(scope)
          @catalog[:passages].where(document_id: documents(scope).select(Sequel[:documents][:id]),
                                    withdrawn: false).count
        end
      end

      # -- notes ------------------------------------------------------------------------

      def notes(args)
        topic = word(args, "topic")
        limit = size(args, "limit", default: Query::Notes::DEFAULT_LIMIT, max: NOTES_MAX_LIMIT)
        catalog = handle(@catalog) or return note(NO_LIBRARY)
        page = Query::Notes.new(catalog: catalog).list(topic: topic, limit: limit)
        shown = page.rows.reject { |row| withheld_class(catalog, row.urn) }
        words = []
        words << ["--topic", topic] if topic
        words += limit_words(limit, Query::Notes)
        json(total: page.total, withheld: page.rows.size - shown.size,
             rows: shown.map { |r| { urn: r.urn, note: r.note, topic: r.topic, tags: r.tags, added: r.added } },
             command: line("note", nil, [["--list"], *words]))
      end

      # -- saved result sets ---------------------------------------------------------

      def sets
        records = @shelf.list
        json(sets: records.map { |record| saved_record(record) }, command: "nabu rerun --list")
      rescue SavedSetShelf::Error => e
        note(e.message)
      end

      def saved_record(record)
        { name: record.name, command: record.command, arguments: Array(record.arguments),
          options: record.options.to_h, command_line: record.command_line,
          total: record.total, total_label: Query::SavedSet.hits(record.total, record.command),
          addresses: Array(record.addresses).size, saved_on: record.saved_on, nabu_version: record.nabu_version,
          state_id: record.state_id, state_since: record.state_since,
          citation: Query::SavedSet.citation(record) }
      end

      def save_set(args)
        name = checked_name(args)
        screen = args["screen"].to_s
        tool, allowed = SAVE_SCREENS[screen] ||
                        raise(InvalidArguments, "a set is saved from Search, Concordance or Lemma")
        given = args["args"]
        raise InvalidArguments, "args must be the page's request" unless given.is_a?(Hash)

        request = given.transform_keys(&:to_s).except(*PAGE_ONLY.fetch(screen, []))
        stranger = request.keys - allowed
        raise InvalidArguments, "#{screen} does not save #{stranger.sort.join(', ')}" unless stranger.empty?

        argv = with_save(Shellwords.split(MCP::EquivalentCommand.build(tool, request).command).drop(1), name)
        output = @runner.call(argv)
        lines = output.to_s.lines.map(&:chomp)
        json(name: name, command: (["nabu"] + argv).map { |w| MCP::EquivalentCommand.quote(w) }.join(" "),
             saved: lines.reverse.find { |l| l.start_with?("saved ") },
             citation: lines.reverse.find { |l| l.start_with?("cite: ") }&.delete_prefix("cite: "))
      rescue Shell::Error => e
        note(failed(e))
      end

      # The command's words with --save NAME before any `--` (a word after
      # it is never read as an option).
      def with_save(words, name)
        at = words.index("--") || words.size
        words[0...at] + ["--save", name] + words[at..]
      end

      def rerun_set(args)
        name = checked_name(args)
        record = @shelf.read(name)
        return note("There is no saved result set named \"#{name}\".") unless record

        output = @runner.call(["rerun", name])
        json(name: name, report: output.to_s.lines.map(&:chomp), citation: Query::SavedSet.citation(record),
             command: "nabu rerun #{MCP::EquivalentCommand.quote(name)}")
      rescue Shell::Error => e
        note(failed(e))
      rescue SavedSetShelf::Error => e
        note(e.message)
      end

      def checked_name(args)
        SavedSetShelf.check_name!(args["name"].to_s)
      rescue SavedSetShelf::Error => e
        raise InvalidArguments, e.message
      end

      def failed(error)
        said = error.stderr.to_s.strip.lines.map(&:strip).reject(&:empty?).last
        "The command line could not do it: #{said || error.message}"
      end

      # -- withholding ----------------------------------------------------------------

      # The held-out licence class of the document +urn+ names (itself, its
      # passage's, or the one its address starts with: a range), or nil.
      def withheld_class(catalog, urn)
        id = document_of(catalog, urn) or return nil
        license = catalog[:documents].join(:sources, id: Sequel[:documents][:source_id])
                                     .where(Sequel[:documents][:id] => id).get(Desk::LICENSE)
        license if MCP::Tools::EXCLUDED_LICENSE_CLASSES.include?(license)
      end

      def document_of(catalog, urn)
        catalog[:documents].where(urn: urn).get(:id) ||
          catalog[:passages].where(urn: urn).get(:document_id) ||
          begin
            parts = urn.split(":")
            starts = (2...parts.size).map { |n| parts.first(n).join(":") }
            catalog[:documents].where(urn: starts).order(Sequel.desc(Sequel.function(:length, :urn))).get(:id)
          end
      end

      def withheld_note(urn, license)
        "#{urn} is held under the licence class #{license}, which these pages do not show."
      end

      def withheld_slice_note(scope)
        "#{scope} holds restricted texts, which these pages do not show; mine it at the command line " \
          "(nabu formulas #{MCP::EquivalentCommand.quote(scope)})."
      end

      # -- helpers --------------------------------------------------------------------

      def handle(slot) = slot.is_a?(Proc) ? slot.call : slot

      def word(args, key)
        value = args[key]
        return nil if value.nil?

        text = value.to_s.strip
        text.empty? ? nil : text
      end

      def size(args, key, default:, max:)
        value = args[key]
        return default if value.nil? || value == ""
        raise InvalidArguments, "#{key} must be a whole number" unless value.is_a?(Integer)

        value.clamp(1, max)
      end

      def limit_words(limit, query) = limit == query::DEFAULT_LIMIT ? [] : [["--limit", limit]]

      def line(command, positional, words)
        parts = ["nabu", command]
        parts << MCP::EquivalentCommand.quote(positional) if positional
        words.each { |switch, value| parts.push(switch, *(value.nil? ? [] : [MCP::EquivalentCommand.quote(value.to_s)])) }
        parts.join(" ")
      end

      def json(payload)
        { content: [{ type: "text", text: JSON.generate(payload) }], isError: false }
      end

      def note(text)
        { content: [{ type: "text", text: text }], isError: false }
      end
    end
  end
end
