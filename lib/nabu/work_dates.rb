# frozen_string_literal: true

require "yaml"
require_relative "errors"

module Nabu
  # The work-level composition dates of classical works
  # (config/work_dates.yml): one row per CTS work urn
  # ("urn:cts:latinLit:phi0474.phi013") with signed not_before/not_after
  # years, a basis word naming what the date is OF (delivered, performed,
  # composed, published, written) and the handbook it is read from. The
  # timeline lane Store::TimelineBuilder::WorkDates dates every original-
  # language document of the work by it. Data, not code: a row without a
  # citation, an unknown basis, a malformed urn or an inverted envelope is
  # refused at load, so a bad row fails loudly, never dates silently.
  class WorkDates
    class ConfigError < Nabu::Error; end

    DEFAULT_PATH = File.expand_path("../../config/work_dates.yml", __dir__)
    BASES = %w[delivered performed composed published written].freeze
    # urn:cts:<namespace>:<textgroup>.<work> — no edition part; either part
    # may end in one letter, as the CSEL editions number some (stoa024b).
    WORK_URN = /\Aurn:cts:(greekLit|latinLit):([a-z]+\d+[a-z]?)\.([a-z]+\d+[a-z]?)\z/
    # The work's original language by CTS namespace: translations are never
    # dated by the work's composition.
    LANGUAGE = { "greekLit" => "grc", "latinLit" => "lat" }.freeze

    # A sibling: a document urn of the same work in a source that does not
    # carry the CTS urn — exact, or a prefix when it ends with "*".
    SIBLING = /\Aurn:[^*\s]+\*?\z/

    # The record of a row's re-reading (the `verified:` block): its status,
    # the source opened (keys of the table's `sources:` legend, joined by
    # "+"), the phrase read on it and the day. "verified": the source gives
    # the row's date or a date inside it; "adjusted": it gave another and the
    # row now follows it; "disputed": the sources read disagree and the row
    # is their envelope; "unverified": no source could be opened, and the
    # row stands as the handbooks were remembered.
    STATUSES = %w[verified adjusted disputed unverified].freeze
    Verification = Data.define(:status, :source, :read, :day)

    Row = Data.define(:urn, :not_before, :not_after, :basis, :citation, :note, :siblings, :verification) do
      def language = LANGUAGE.fetch(WORK_URN.match(urn)[1])

      # The prefix every document urn of the work begins with.
      def prefix = "#{urn}."
    end

    def self.load(path)
      return nil unless File.file?(path)

      new(YAML.safe_load_file(path) || {})
    end

    # The config-repo table, memoized per process.
    def self.default
      return @default if defined?(@default)

      @default = load(DEFAULT_PATH)
    end

    def self.reset!
      remove_instance_variable(:@default) if defined?(@default)
    end

    attr_reader :rows, :sources

    # The Greek siblings every greekLit work has by its TLG numbers: GLAUx
    # ("urn:nabu:glaux:0085-002", lettered parts "…-002a" included) and
    # Diorisis ("urn:nabu:diorisis:0085:002") — the keys the TLG concordance
    # lane reads.
    def self.greek_siblings(urn)
      match = /\Aurn:cts:greekLit:tlg(\d{4})\.tlg(\d{3})\z/.match(urn) or return []

      ["urn:nabu:glaux:#{match[1]}-#{match[2]}*", "urn:nabu:diorisis:#{match[1]}:#{match[2]}"]
    end

    def initialize(doc)
      @sources = (doc["sources"] || {}).to_h { |key, text| [key.to_s, text.to_s] }.freeze
      siblings = parse_siblings(doc["siblings"] || {}, (doc["works"] || {}).keys.map(&:to_s))
      @rows = (doc["works"] || {}).map do |urn, spec|
        parse_row(urn.to_s, spec || {}, siblings.fetch(urn.to_s, []) + self.class.greek_siblings(urn.to_s))
      end.freeze
    end

    def lookup(urn) = @rows.find { |row| row.urn == urn }

    private

    def parse_siblings(spec, works)
      spec.to_h do |work, urns|
        unless works.include?(work.to_s)
          raise ConfigError,
                "work_dates: siblings name #{work}, which no works row dates"
        end

        urns = Array(urns).map(&:to_s)
        bad = urns.grep_v(SIBLING)
        if bad.any?
          raise ConfigError,
                "work_dates: #{work} sibling #{bad.first.inspect} is not an urn (a * only at its end)"
        end

        [work.to_s, urns]
      end
    end

    def parse_row(urn, spec, siblings)
      raise ConfigError, "work_dates: #{urn.inspect} is not a CTS work urn (textgroup.work)" unless WORK_URN.match?(urn)

      citation = spec["citation"].to_s.strip
      raise ConfigError, "work_dates: #{urn} carries no citation" if citation.empty?

      basis = spec["basis"].to_s
      unless BASES.include?(basis)
        raise ConfigError,
              "work_dates: #{urn} basis #{basis.inspect} is not one of #{BASES.join(', ')}"
      end

      not_before = year(urn, spec, "not_before")
      not_after = year(urn, spec, "not_after")
      if not_before > not_after
        raise ConfigError,
              "work_dates: #{urn} not_before #{not_before} is after not_after #{not_after}"
      end

      Row.new(urn: urn, not_before: not_before, not_after: not_after, basis: basis, citation: citation,
              note: spec["note"]&.to_s, siblings: siblings.freeze, verification: verification(urn, spec["verified"]))
    end

    def verification(urn, spec)
      return nil if spec.nil?

      status = spec["status"].to_s
      unless STATUSES.include?(status)
        raise ConfigError, "work_dates: #{urn} verified status #{status.inspect} is not one of #{STATUSES.join(', ')}"
      end

      record = Verification.new(status: status, source: spec["source"]&.to_s, read: spec["read"]&.to_s,
                                day: spec["day"]&.to_s)
      checked!(urn, record) unless status == "unverified"
      record
    end

    # A checked row names the source it read (every key in the legend) and
    # the phrase it read there.
    def checked!(urn, record)
      raise ConfigError, "work_dates: #{urn} is #{record.status} but names no source" if record.source.to_s.strip.empty?
      if record.read.to_s.strip.empty?
        raise ConfigError,
              "work_dates: #{urn} is #{record.status} but quotes nothing read"
      end

      unknown = record.source.split("+").reject { |key| @sources.key?(key) }
      return if unknown.empty?

      raise ConfigError, "work_dates: #{urn} cites #{unknown.join(', ')}, which the sources legend does not define"
    end

    def year(urn, spec, key)
      value = Integer(spec.fetch(key) { raise ConfigError, "work_dates: #{urn} lacks #{key}" })
      raise ConfigError, "work_dates: #{urn} #{key} is year 0 (there is none)" if value.zero?

      value
    rescue ArgumentError, TypeError
      raise ConfigError, "work_dates: #{urn} #{key} #{spec[key].inspect} is not a year"
    end
  end
end
