# frozen_string_literal: true

require "etc"
require "open3"
require "socket"

module Nabu
  module Ops
    # What a public surface must never carry about the machine it was
    # written on: its home directory, its account name as a path segment,
    # its host name, the committer's private address, a timestamp stamped
    # with a local UTC offset — and anyone's home directory at all, unless
    # it is a placeholder or upstream's own bytes.
    #
    # Shared by the suite guard (test/public_hygiene_test.rb, over every
    # tracked file) and the hook pack (lib/nabu/ops/git_hooks.rb, over
    # staged lines and commit messages). The machine's own values are read
    # at run time and never written down: a tracked list of them would be
    # the very leak it guards against.
    #
    # Stdlib only and cheap: the hooks load it on every commit.
    module MachineTraces
      # A home directory starting a path: "/Users/<name>" or
      # "/home/<name>" not preceded by a host, a word or a path segment —
      # so "https://example.org/home/page" and "de/home/x" are not homes.
      HOME_PATH = %r{(?<![\w.\-/])/(?:Users|home)/([A-Za-z0-9._-]+)}

      # Names that are not a person's home: generic placeholders and the
      # macOS shared folder. A short list by design — a new entry is a
      # deliberate act with its reason.
      PLACEHOLDER_HOMES = {
        "x" => "a placeholder in a Windows path test",
        "user" => "the generic placeholder",
        "Shared" => "the macOS shared folder, nobody's home"
      }.freeze

      # A timestamp carrying a non-zero UTC offset: the offset names the
      # writer's time zone. Public text stamps UTC (or a date alone).
      LOCAL_TIMESTAMP = /
        \b\d{4}-\d{2}-\d{2}[T\ ]\d{2}:\d{2}(?::\d{2}(?:\.\d+)?)? # date and time
        \s?[+-](?!00:?00)(?:0\d|1[0-4]):?[0-5]\d\b             # a non-zero offset
      /x

      # The project's public identities (the author guard's allowlist).
      PUBLIC_EMAIL = /@(?:users\.noreply\.github\.com|nabu\.ac)\z/

      HOST_SUFFIXES = %w[local lan home localdomain].freeze

      module_function

      # The running machine's values (read, never stored).
      def local
        { home: Dir.home, account: Etc.getlogin || ENV.fetch("USER", nil),
          host: Socket.gethostname, email: git_email }
      rescue ArgumentError, SystemCallError
        { home: nil, account: nil, host: nil, email: nil }
      end

      # [[pattern, reason], ...] for one machine. Degenerate values (a root
      # home, a one-letter account or host) mint no pattern rather than
      # one that would match everything.
      def patterns(home:, account:, host:, email: nil)
        list = []
        if home && home.size > 1 && home != "/"
          list << [/#{Regexp.escape(home.chomp('/'))}(?![\w.-])/, "this machine's home directory"]
        end
        if account && account.size >= 2
          list << [%r{(?<=/)#{Regexp.escape(account)}(?=/)}, "this machine's account name as a path segment"]
        end
        list << host_pattern(host) if host && host.split(".").first.to_s.size >= 2
        if email&.include?("@") && !email.match?(PUBLIC_EMAIL)
          list << [/#{Regexp.escape(email)}/i, "the committer's private address"]
        end
        list
      end

      def host_pattern(host)
        short = Regexp.escape(host.split(".").first)
        shapes = ["\\b#{short}\\.(?:#{HOST_SUFFIXES.join('|')})\\b", "[\\w.+-]@#{short}\\b(?!\\.)",
                  "\\b#{short}:[~/]"]
        shapes << Regexp.escape(host) if host.include?(".")
        [Regexp.new(shapes.join("|"), Regexp::IGNORECASE), "this machine's host name"]
      end

      # [[line_no, reason], ...] of +text+ against +patterns+ — one per
      # offending line and reason. The matched value is never echoed.
      def offenses(text, patterns)
        return [] if patterns.empty?

        found = []
        scrub(text).each_line.with_index(1) do |line, line_no|
          patterns.each { |pattern, reason| found << [line_no, reason] if line.match?(pattern) }
        end
        found
      end

      # The home-directory names in +text+ that are not placeholders.
      def foreign_homes(text)
        scrub(text).scan(HOME_PATH).flatten.uniq - PLACEHOLDER_HOMES.keys
      end

      def scrub(text)
        text.dup.force_encoding(Encoding::UTF_8).scrub("?")
      end

      def git_email
        out, status = Open3.capture2("git", "config", "user.email")
        status.success? ? out.strip : nil
      rescue SystemCallError
        nil
      end
    end
  end
end
