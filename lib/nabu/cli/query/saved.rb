# frozen_string_literal: true

require "date"
require "stringio"
require_relative "../../query/saved_set"
require_relative "../../saved_set_shelf"
require_relative "../../ops/library_state"

# Nabu::CLI — the saved result set: `search|concord|lemma … --save NAME`
# and `nabu rerun`. A partial of lib/nabu/cli/query.rb, which loads it.
module Nabu
  class CLI < Thor
    desc "rerun [NAME]", "Run a saved result set again on today's library and say what changed"
    long_desc <<~HELP, wrap: false
      A result set is saved by adding --save NAME to search, concord or
      lemma: the command prints as always, then one line saying it saved,
      and the citation of the set. What is kept, under local/saved-sets/
      (the reader's own data: a rebuild never touches it): the query, every
      filter given, the LIBRARY STATE the command ran on (the identifier
      `nabu cite` prints), the total and the hit addresses, in order.
      Saving again under a name replaces it.

      `nabu rerun NAME` runs the same command on today's library and
      compares: the two library states, the total before and after, the
      addresses added and gone. "unchanged" means the same addresses in the
      same order and the same total. The saved set itself is never
      rewritten by a rerun.

      The total is the command's own figure: the hits shown (search), the
      matching passages (concord), the attestations (lemma); the addresses
      are the hit lines (search), the KWIC lines (concord), every address
      the card prints (lemma).

      --list lists every saved set; --cite prints the citation of one
      without running it; --show prints today's output above the
      comparison.

      Examples:
        nabu search "Gallia est omnis divisa" --source perseus-latin --save gallia
        nabu rerun gallia
        nabu rerun gallia --cite
        nabu rerun --list
    HELP
    option :list, type: :boolean, default: false, desc: "List every saved result set"
    option :cite, type: :boolean, default: false, desc: "Print the saved set's citation line without running it"
    option :show, type: :boolean, default: false, desc: "Print today's output of the command above the comparison"
    def rerun(name = nil)
      shelf = Nabu::SavedSetShelf.new(dir: Nabu::SavedSetShelf.dir(Nabu::Config.load))
      return rerun_list(shelf) if options[:list]
      raise Thor::Error, "rerun: name a saved set, or pass --list" if name.nil?

      record = shelf.read(name)
      raise Thor::Error, "rerun: no saved result set named \"#{name}\" (nabu rerun --list names them)" unless record
      return say(Nabu::Query::SavedSet.citation(record)) if options[:cite]

      rerun_report(record)
    rescue Nabu::Error => e
      raise Thor::Error, e.message
    end

    # The commands that take --save NAME. Each keeps its own body: this
    # module, prepended to the CLI, runs the command under a copy of its
    # output and writes the set once the command has succeeded.
    module SavedSetCommands
      Nabu::Query::SavedSet::COMMANDS.each do |command|
        define_method(command) do |*args|
          return super(*args) if options[:save].nil?

          target = method(command).super_method
          unless saved_set_arity?(target, args.size)
            self.class.handle_argument_error(self.class.all_commands[command], nil, args, target.arity)
          end
          saving_result_set(command, args) { super(*args) }
        end
      end
    end
    prepend SavedSetCommands

    # $stdout while a --save command runs: everything reaches the reader
    # as usual, and a copy is kept to read the addresses from.
    class SavedSetTee
      def initialize(out, copy)
        @out = out
        @copy = copy
      end

      %i[write print puts printf <<].each do |name|
        define_method(name) do |*args|
          @copy.public_send(name, *args)
          @out.public_send(name, *args)
        end
      end

      def respond_to_missing?(name, include_private = false) = @out.respond_to?(name, include_private)

      def method_missing(name, ...)
        @out.respond_to?(name) ? @out.public_send(name, ...) : super
      end
    end

    no_commands do
      def saved_set_arity?(target, given)
        params = target.parameters
        return true if params.any? { |kind, _| kind == :rest }

        required = params.count { |kind, _| kind == :req }
        given.between?(required, required + params.count { |kind, _| kind == :opt })
      end

      def saving_result_set(command, args)
        name = options[:save]
        Nabu::SavedSetShelf.check_name!(name)
        copy = StringIO.new
        original = $stdout
        $stdout = SavedSetTee.new(original, copy)
        begin
          result = yield
        ensure
          $stdout = original
        end
        save_result_set(command, args, name, copy.string)
        result
      rescue Nabu::SavedSetShelf::Error => e
        raise Thor::Error, e.message
      end

      def save_result_set(command, args, name, output)
        config = Nabu::Config.load
        addresses, total = Nabu::Query::SavedSet.extract(command, output)
        state = saved_set_state(config)
        arguments = Array(args).compact.map(&:to_s).reject(&:empty?)
        filters = saved_set_filters(command, options)
        record = Nabu::Query::SavedSet::Record.new(
          name: name, command: command, arguments: arguments, options: filters,
          command_line: Nabu::Query::SavedSet.command_line(command, arguments, saved_set_flags(command, filters)),
          saved_on: Date.today.iso8601, nabu_version: Nabu::VERSION,
          state_id: state&.id, state_since: state&.since&.iso8601, total: total, addresses: addresses
        )
        Nabu::SavedSetShelf.new(dir: Nabu::SavedSetShelf.dir(config)).write(record)
        say "saved \"#{name}\": #{Nabu::Query::SavedSet.hits(total, command)} · " \
            "library state #{saved_state_label(record)}"
        say "cite: #{Nabu::Query::SavedSet.citation(record)}"
      end

      # The live library state (Ops::LibraryState, as `nabu cite` prints
      # it); nil without a catalog.
      def saved_set_state(config)
        catalog = open_catalog(config)
        ledger = open_readonly_ledger(config)
        Nabu::Ops::LibraryState.current(catalog: catalog, ledger: ledger)
      ensure
        catalog&.disconnect
        ledger&.disconnect
      end

      def saved_state_label(record)
        return "not computed" unless record.state_id

        record.state_since ? "#{record.state_id} (#{record.state_since})" : "#{record.state_id} (not yet recorded)"
      end

      # { option name => value } for every option given away from its
      # default (the --save itself left out), in the command's own order.
      def saved_set_filters(command, given)
        saved_set_option_specs(command).each_with_object({}) do |(key, spec), kept|
          next if key == "save" || !given.key?(key)

          value = given[key]
          next if value.nil? || value == spec.default || (value.respond_to?(:empty?) && value.empty?)

          kept[key] = value
        end
      end

      def saved_set_option_specs(command)
        specs = self.class.class_options.merge(self.class.all_commands.fetch(command).options)
        specs.transform_keys(&:to_s)
      end

      # The argv pieces of +filters+: ["--limit", "5"], ["--gold-only"].
      def saved_set_flags(command, filters)
        specs = saved_set_option_specs(command)
        filters.flat_map do |key, value|
          spec = specs[key]
          switch = spec ? spec.switch_name : "--#{key.tr('_', '-')}"
          if value == true then [[switch]]
          elsif value == false then [["--no-#{switch.delete_prefix('--')}"]]
          else Array(value).map { |each| [switch, each.to_s] }
          end
        end
      end

      def rerun_list(shelf)
        records = shelf.list
        return say("no saved result sets (save one: nabu search QUERY --save NAME)") if records.empty?

        records.each do |record|
          total = Nabu::Query::SavedSet.hits(record.total, record.command)
          say "#{record.name}  #{record.command_line}  · #{total} · " \
              "library state #{saved_state_label(record)} · saved #{record.saved_on}"
        end
      end

      def rerun_report(record)
        config = Nabu::Config.load
        argv = Nabu::Query::SavedSet.argv(record.command, record.arguments,
                                          saved_set_flags(record.command, record.options.to_h))
        output, error, status = rerun_capture(argv)
        unless status.nil? || status.zero?
          raise Thor::Error, "rerun: #{record.command_line} failed on today's library: #{error.strip}"
        end

        $stdout.write(output) if options[:show]
        addresses, total = Nabu::Query::SavedSet.extract(record.command, output)
        state = saved_set_state(config)
        change = Nabu::Query::SavedSet.compare(record, addresses: addresses, total: total, state_id: state&.id)
        print_rerun(record, change, state)
      end

      # Run +argv+ in this process with its output kept, not shown.
      def rerun_capture(argv)
        out = StringIO.new
        err = StringIO.new
        original_out = $stdout
        original_err = $stderr
        $stdout = out
        $stderr = err
        status = nil
        begin
          self.class.start(argv)
        rescue SystemExit => e
          status = e.status
        ensure
          $stdout = original_out
          $stderr = original_err
        end
        [out.string, err.string, status]
      end

      def print_rerun(record, change, state)
        say "rerun \"#{record.name}\": #{record.command_line}"
        say "  saved #{record.saved_on} on Nabu #{record.nabu_version}; today on Nabu #{Nabu::VERSION}"
        today = state ? state.label : "not computed"
        if change.state_moved?
          say "  library state #{saved_state_label(record)} → #{today}"
        else
          say "  library state #{saved_state_label(record)}, the same today"
        end
        say "  total: #{change.total_before} → #{change.total_after}"
        print_rerun_change(change)
        say "cite: #{Nabu::Query::SavedSet.citation(record)}"
      end

      def print_rerun_change(change)
        if change.unchanged?
          moved = change.state_moved? ? " (the library state moved; these hits did not)" : ""
          say "unchanged: the same addresses in the same order, and the same total#{moved}"
        elsif change.added.empty? && change.gone.empty? && change.reordered?
          say "changed: the same addresses in a new order"
        else
          say "changed: #{change.added.size} added, #{change.gone.size} gone"
          change.added.each { |urn| say "  + #{urn}" }
          change.gone.each { |urn| say "  - #{urn}" }
        end
      end
    end
  end
end
