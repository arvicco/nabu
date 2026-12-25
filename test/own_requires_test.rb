# frozen_string_literal: true

require_relative "test_helper"

# bin/nabu loads the library by path and never puts lib/ on the load path, so
# a file under lib/ that asks for one of the library's own files by name
# (`require "nabu/…"`) loads in the suite, which runs with -I lib, and fails
# in the command. A sync ended on such a LoadError once; this pins the rule.
class OwnRequiresTest < Minitest::Test
  LIB = File.expand_path("../lib", __dir__)

  # Run with -I lib by its own rake task, never by the command.
  ALLOWED = %w[nabu/store/text_normalized_diet.rb].freeze

  def test_library_files_load_their_siblings_by_relative_path
    offenders = Dir.glob(File.join(LIB, "**", "*.rb")).filter_map do |path|
      rel = path.delete_prefix("#{LIB}/")
      next if ALLOWED.include?(rel)

      lines = File.readlines(path, encoding: "UTF-8").each_with_index.select do |line, _|
        line.match?(%r{\A\s*require\s+["']nabu/})
      end
      "#{rel}:#{lines.first.last + 1}" unless lines.empty?
    end
    assert_empty offenders, "require the library's own files with require_relative (bin/nabu has no -I lib)"
  end
end
