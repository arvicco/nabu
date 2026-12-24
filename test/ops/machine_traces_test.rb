# frozen_string_literal: true

require "test_helper"
require "nabu/ops/machine_traces"

module Ops
  # Nabu::Ops::MachineTraces — what a public surface must never carry
  # about the machine it was written on. Every specimen here is assembled
  # from an invented machine (or from the running one at runtime), so this
  # file never carries a real home path literally.
  class MachineTracesTest < Minitest::Test
    M = Nabu::Ops::MachineTraces
    USERS = "/Users"
    HOME = "/home"
    PLUS = "+"
    MINUS = "-"

    def patterns(email: nil)
      M.patterns(home: "#{USERS}/ada", account: "ada", host: "lovelace.example.net", email: email)
    end

    def reasons(text, email: nil)
      M.offenses(text, patterns(email: email)).map(&:last)
    end

    def test_the_home_directory_is_caught_with_its_line
      offenses = M.offenses("one\nsee #{USERS}/ada/Dev/nabu/Gemfile\n", patterns)
      assert_equal [[2, "this machine's home directory"]], offenses.first(1)
    end

    def test_the_account_name_as_a_path_segment_is_caught
      assert_includes reasons("open #{HOME}/ada/scans/x.pdf"), "this machine's account name as a path segment"
      assert_includes reasons("/var/folders/ada/T"), "this machine's account name as a path segment"
    end

    def test_the_account_name_as_a_word_passes
      assert_empty reasons("Ada Lovelace wrote the notes; adapters/ada.rb is not a home")
    end

    def test_the_host_name_is_caught_only_in_host_shapes
      %w[lovelace.local ada@lovelace lovelace:~/Dev lovelace.lan].each do |shape|
        refute_empty reasons("ssh #{shape}"), "must catch #{shape.inspect}"
      end
      assert_empty reasons("the Lovelace edition; @lovelace = source(\"x\")"),
                   "the host name as a plain word or an instance variable passes"
    end

    def test_a_private_address_is_caught_and_a_public_one_ignored
      assert_includes reasons("write to ada@example.org", email: "ada@example.org"), "the committer's private address"
      public_only = M.patterns(home: "/nowhere", account: "x", host: "h", email: "1+ada@users.noreply.github.com")
      assert_empty(public_only.select { |_, reason| reason.include?("address") })
    end

    def test_degenerate_values_mint_no_pattern
      assert_empty M.patterns(home: "/", account: nil, host: "", email: nil)
    end

    def test_foreign_homes_skip_urls_and_relative_paths_and_placeholders
      text = "#{USERS}/someone/x https://example.org#{HOME}/page de#{HOME}/bib C:#{USERS}/x/db #{USERS}/Shared/i"
      assert_equal ["someone"], M.foreign_homes(text)
      assert_equal ["other"], M.foreign_homes("file:#{HOME}/other/x and = #{HOME}/other/y")
    end

    # Specimens split at the offset so this file never matches the pattern.
    def test_a_local_timestamp_offset_is_caught_and_utc_passes
      assert M::LOCAL_TIMESTAMP.match?("stamped 2026-12-24T10:00:00#{PLUS}03:00")
      assert M::LOCAL_TIMESTAMP.match?("stamped 2026-12-24 10:00 #{MINUS}0530")
      refute M::LOCAL_TIMESTAMP.match?("stamped 2026-12-24T10:00:00+00:00")
      refute M::LOCAL_TIMESTAMP.match?("stamped 2026-12-24T10:00:00Z")
      refute M::LOCAL_TIMESTAMP.match?("U+0300 COMBINING GRAVE")
    end

    def test_the_running_machine_yields_its_own_patterns
      local = M.local
      assert_equal Dir.home, local[:home]
      assert(M.patterns(**local).any? { |pattern, _| pattern.match?("#{Dir.home}/x") })
    end
  end
end
