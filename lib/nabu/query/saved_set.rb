# frozen_string_literal: true

module Nabu
  module Query
    # A saved result set (`search|concord|lemma … --save NAME`, `nabu
    # rerun NAME`): the pure half. It reads the hit addresses and the total
    # off a command's own printed output, writes the command line a
    # citation quotes, and compares a saved run with today's. The record
    # itself is written and read only by its gateway, Nabu::SavedSetShelf
    # (architecture §16); nothing here touches a file or a database.
    #
    # The addresses are read from the output the reader saw, so every mode
    # of a command (a lemma search, a count, a browse) is saved the same
    # way, with no second code path to drift from the page:
    #
    # - search: each line that OPENS with an address (a hit line);
    # - concord: the last address on each line (the KWIC line's own);
    # - lemma: every address the card prints, in order.
    #
    # The total is the command's own footer figure (TOTALS); where a mode
    # prints none, the number of addresses stands in.
    module SavedSet
      # const: the commands that take --save (a closed CLI list, not a corpus claim)
      COMMANDS = %w[search concord lemma].freeze
      ADDRESS = /urn:[^\s\[\]()<>"',;]+/
      HIT_LINE = /\A(#{ADDRESS})/o
      ESCAPES = /\e\[[0-9;]*m/
      # The footer each command prints its total in; the LAST match counts.
      TOTALS = {
        "search" => [/^([\d,]+) (?:hits?|passages? match(?:es)?|matches)\b/, /^(no) matches\b/],
        "concord" => [/^[\d,]+ lines? of ([\d,]+) matching passages?\b/, /^(no) (?:matches|lines)\b/],
        "lemma" => [/^lemma: ([\d,]+) attestations?\b/]
      }.freeze

      Record = Data.define(:name, :command, :arguments, :options, :command_line, :saved_on, :nabu_version,
                           :state_id, :state_since, :total, :addresses) do
        def self.from_h(hash)
          new(**members.to_h { |key| [key, hash[key.to_s]] })
        end

        def to_h = members.to_h { |key| [key.to_s, public_send(key)] }
      end

      # The difference between a saved run and today's.
      Change = Data.define(:added, :gone, :total_before, :total_after, :state_before, :state_after,
                           :reordered) do
        def unchanged? = added.empty? && gone.empty? && !reordered && total_before == total_after
        def reordered? = reordered
        def state_moved? = state_before != state_after
      end

      module_function

      # [addresses (ordered, each once), total] from +output+ of +command+.
      def extract(command, output)
        lines = output.to_s.gsub(ESCAPES, "").lines.map(&:chomp)
        addresses = lines.flat_map { |line| line_addresses(command, line) }.uniq
        [addresses, total(command, lines) || addresses.size]
      end

      def line_addresses(command, line)
        case command
        when "search" then line[HIT_LINE, 1] ? [line[HIT_LINE, 1]] : []
        when "concord" then line.scan(ADDRESS).last(1)
        else line.scan(ADDRESS)
        end
      end

      def total(command, lines)
        found = nil
        lines.each do |line|
          TOTALS.fetch(command, []).each do |pattern|
            value = line[pattern, 1] or next
            found = value == "no" ? 0 : Integer(value.delete(","), 10)
          end
        end
        found
      end

      # The command as a reader types it: +flags+ is a list of argv pieces
      # per option (["--limit", "5"], ["--gold-only"]).
      def command_line(command, arguments, flags)
        ["nabu", *argv(command, arguments, flags).map { |arg| quote(arg) }].join(" ")
      end

      # The command's argv: the arguments, then the options — or, when an
      # argument starts with "-" (a query typed after "--"), the options,
      # "--", then the arguments, so the argument is not read as an option.
      def argv(command, arguments, flags)
        arguments = Array(arguments).map(&:to_s)
        options = flags.flatten.map(&:to_s)
        return [command, *arguments, *options] unless arguments.any? { |arg| arg.start_with?("-") }

        [command, *options, "--", *arguments]
      end

      def quote(arg)
        text = arg.to_s
        return text if text.match?(%r{\A[\p{L}\p{M}\p{N}_.,:/=+*@%^-]+\z})

        "\"#{text.gsub(/(["\\$`])/, '\\\\\1')}\""
      end

      # Today's run against the saved +record+.
      def compare(record, addresses:, total:, state_id:)
        before = Array(record.addresses)
        kept_before = before & addresses
        kept_after = addresses & before
        Change.new(added: addresses - before, gone: before - addresses, total_before: record.total,
                   total_after: total, state_before: record.state_id, state_after: state_id,
                   reordered: kept_before != kept_after)
      end

      # The total in the command's own words: the hits shown (search), the
      # matching passages (concord), the attestations (lemma).
      # const: one noun pair per command that takes --save
      NOUNS = { "concord" => ["matching passage", "matching passages"],
                "lemma" => %w[attestation attestations] }.freeze

      def hits(count, command = "search")
        one, many = NOUNS.fetch(command, %w[hit hits])
        digits = count.to_i.to_s.reverse.scan(/\d{1,3}/).join(",").reverse
        "#{digits} #{count.to_i == 1 ? one : many}"
      end

      # The citation line of a saved set.
      def citation(record)
        state = record.state_since ? "#{record.state_id} (#{record.state_since})" : record.state_id.to_s
        "Nabu result set \"#{record.name}\": #{record.command_line} — #{hits(record.total, record.command)}, " \
          "library state #{state}, Nabu #{record.nabu_version}, saved #{record.saved_on}."
      end
    end
  end
end
