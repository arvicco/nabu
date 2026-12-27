# frozen_string_literal: true

require "yaml"
require_relative "config"
require_relative "sign_name_grammar"

module Nabu
  # The sound values and letter order of the historic alphabets whose
  # Unicode names carry a letter's name but not its value (Ugaritic,
  # Gothic, Phoenician) — config/sign_values.yml, each table from the
  # handbook it names. Read by the Unicode sign card beside the fields the
  # name gives (SignNameGrammar), in the same Field shape, each with its
  # source.
  module SignValues
    PATH = File.join(Nabu::Config::PROJECT_ROOT, "config", "sign_values.yml")

    def self.table(path: PATH)
      (@table ||= {})[path] ||= YAML.safe_load_file(path)
    end

    def self.reset! = (@table = nil)

    # The fields for one code point: its sound value (when the letter has
    # one) and its position in the script's own letter order. [] for a code
    # point no table covers.
    def self.fields(codepoint, path: PATH)
      table(path: path).each_value do |row|
        index = codepoint - Integer(row.fetch("first"), 16)
        values = row.fetch("values")
        next unless index.between?(0, values.size - 1)

        source = row.fetch("source")
        rows = []
        value = values[index]
        rows << SignNameGrammar::Field.new(label: "sound value", value: value.to_s, source: source) if value
        rows << SignNameGrammar::Field.new(label: "position in the #{row.fetch('position')}",
                                           value: "#{index + 1} of #{values.size}", source: source)
        return rows
      end
      []
    end
  end
end
