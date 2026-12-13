# frozen_string_literal: true

require "yaml"

module Nabu
  # The ruled Latin author concordance (config/phi_concordance.yml): one
  # row per CTS textgroup of the Latin CTS editions (phi0690, stoa0045),
  # naming the Musisque Deoque author code of the same person (VERG), or
  # declaring the textgroup deliberately unjoined. The two numbering
  # systems never meet upstream; this table is the join the
  # PhiConcordanceDates timeline lane reads. Data, not code — every row
  # carries its reasoning (`note`), and extending it is a ruled YAML edit
  # (the WorkEras precedent).
  class PhiConcordance
    class ConfigError < Nabu::Error; end

    TEXTGROUP = /\A(?:phi|stoa)\d{4}\z/

    attr_reader :witness, :targets

    def self.load(path)
      return nil unless File.file?(path)

      new(YAML.safe_load_file(path) || {})
    end

    # The config-repo table, memoized per process (ruled config data).
    def self.default
      return @default if defined?(@default)

      @default = load(File.join(Nabu::Config::PROJECT_ROOT, "config", "phi_concordance.yml"))
    end

    def self.reset!
      remove_instance_variable(:@default) if defined?(@default)
    end

    def initialize(doc)
      @witness = doc.fetch("witness", "mqdq").to_s
      @targets = Array(doc["targets"]).map(&:to_s).freeze
      @authors = (doc["authors"] || {}).to_h { |textgroup, row| parse_row(textgroup.to_s, row || {}) }
    end

    def textgroups = @authors.keys

    # The witness author code for +textgroup+, or nil (unknown textgroup,
    # or one declared without a witness author).
    def author_for(textgroup) = @authors.dig(textgroup, :author)

    def note(textgroup) = @authors.dig(textgroup, :note)

    private

    def parse_row(textgroup, row)
      unless textgroup.match?(TEXTGROUP)
        raise ConfigError, "phi_concordance: #{textgroup.inspect} is not a phi/stoa textgroup"
      end
      raise ConfigError, "phi_concordance: #{textgroup} carries no note" if row["note"].to_s.strip.empty?

      author = row[@witness]&.to_s
      [textgroup, { author: author, note: row["note"].to_s }]
    end
  end
end
