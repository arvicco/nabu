# frozen_string_literal: true

require "test_helper"

# Every tracked path must be one Windows can create, or a checkout — and the
# zip a reader downloads — fails before anything runs (the first Windows CI
# run died at checkout on a fixture directory named "Register ", with
# upstream's trailing space). Windows refuses: a path component ending in a
# space or a dot, the characters < > : " | ? * and control characters, the
# reserved device names (CON, PRN, AUX, NUL, COM1–9, LPT1–9, with or without
# an extension), two paths differing only by case (one silently overwrites
# the other), and very long paths (the classic 260-character limit, less
# room for the folder a reader unpacks into).
class WindowsSafePathsTest < Minitest::Test
  ROOT = Nabu::Config::PROJECT_ROOT
  MAX_LENGTH = 240
  RESERVED = /\A(?:CON|PRN|AUX|NUL|COM[1-9¹²³]|LPT[1-9¹²³])(?:\..*)?\z/i
  FORBIDDEN = /[<>:"|?*\x00-\x1f]/

  # Why +path+ cannot exist on Windows, or nil when it can (case collisions
  # are a property of the whole list — see #case_collisions).
  def self.unsafe_reason(path)
    return "longer than #{MAX_LENGTH} characters (#{path.length})" if path.length > MAX_LENGTH

    path.split("/").each do |component|
      return "component #{component.inspect} ends in a space or a dot" if component.end_with?(" ", ".")
      return "component #{component.inspect} holds a character Windows forbids" if component.match?(FORBIDDEN)
      return "component #{component.inspect} is a reserved device name" if component.match?(RESERVED)
    end
    nil
  end

  # Groups of paths (or directory prefixes) that differ only by case.
  def self.case_collisions(paths)
    spellings = Hash.new { |hash, key| hash[key] = [] }
    paths.each do |path|
      parts = path.split("/")
      (1..parts.size).each do |depth|
        prefix = parts.first(depth).join("/")
        spellings[prefix.downcase] << prefix
      end
    end
    spellings.values.map(&:uniq).select { |group| group.size > 1 }
  end

  def test_every_tracked_path_is_one_windows_can_create
    offenders = tracked_files.filter_map do |path|
      reason = self.class.unsafe_reason(path)
      "#{path.inspect}: #{reason}" if reason
    end
    assert_empty offenders, "tracked paths Windows cannot check out — rename them (a fixture keeps " \
                            "upstream's name in its README and its test, never in the tree)"
  end

  def test_no_two_tracked_paths_differ_only_by_case
    assert_empty self.class.case_collisions(tracked_files)
  end

  def test_the_rule_names_each_shape_windows_refuses
    {
      "test/fixtures/x/Register /CURRENT Register/a.xml" => /ends in a space/,
      "docs/notes./a.md" => /ends in a space or a dot/,
      "a/what?.txt" => /forbids/,
      "a/b:c.txt" => /forbids/,
      "a/aux.rb" => /reserved/,
      "a/COM1" => /reserved/,
      "a/lpt9.log" => /reserved/,
      "a/#{'x' * 250}" => /longer than/
    }.each do |path, reason|
      assert_match reason, self.class.unsafe_reason(path).to_s, path
    end
    %w[a/auxiliary.rb a/console.rb a/.gitignore test/fixtures/x/Register/a.xml].each do |path|
      assert_nil self.class.unsafe_reason(path), path
    end
    assert_equal [%w[a/Readme.md a/README.md]], self.class.case_collisions(%w[a/Readme.md a/README.md b.txt])
    assert_equal [%w[x/Data x/data]], self.class.case_collisions(%w[x/Data/a x/data/b])
  end

  private

  # -z: unquoted paths, so a space, a quote or a non-ASCII name reaches the
  # rule exactly as git stores it.
  def tracked_files
    Nabu::Shell.run("git", "-C", ROOT, "ls-files", "-z").force_encoding(Encoding::UTF_8).split("\0")
  rescue Nabu::Shell::Error
    skip "no git checkout — the guard runs where the tree is tracked"
  end
end
