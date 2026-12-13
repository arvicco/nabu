# frozen_string_literal: true

require "yaml"
require_relative "../lects"
require_relative "../cldf_spine"
require_relative "language_aliases"

module Nabu
  module Query
    # The guard over Query::LanguageAliases: given the codes the catalog
    # actually STORES, name every place where one registry language is held
    # under a code the alias table does not connect to it. Two checks:
    #
    # - unmapped two-letter code: a stored ISO 639-1-shaped code the
    #   registry neither anchors nor aliases;
    # - unconnected twin: a registry anchor whose Glottolog languoid carries
    #   an ISO 639-3 code different from the anchor, that code is stored,
    #   is not itself a registry anchor, and the table does not join it to
    #   the anchor (the dan/da shape). The languoid is the anchor's
    #   `glottocode:` in lects.yml; an anchor without one is matched by its
    #   name to the ONE Glottolog language-level languoid of that exact name
    #   (no match or several = no claim). Glottolog comes from the
    #   cldf-spine module (canonical/cldf-spine/glottolog/languages.csv).
    #
    # Read-only and cheap: the stored codes come from the per-source
    # language census and the dictionary shelves, never a passage scan.
    class LanguageAliasAudit
      Finding = Data.define(:check, :code, :anchor, :basis) do
        def to_s
          case check
          when :two_letter then "#{code}: a stored two-letter code the registry neither anchors nor aliases"
          else "#{code}: stored, the ISO 639-3 code of the registry's #{anchor} (#{basis}), not aliased to it"
          end
        end
      end

      TWO_LETTER = /\A[a-z]{2}\z/

      # +anchors+: lects.yml's `anchors:` hash; +languoids+: Glottolog's
      # {glottocode => CldfSpine::Languoid} ({} = the twin check off).
      def initialize(aliases:, anchors:, languoids:)
        @aliases = aliases
        @anchors = anchors
        @languoids = languoids
        @by_name = languoids.each_value.select { |languoid| languoid.level == "language" && languoid.iso }
                                       .group_by(&:name)
                                       .select { |_name, group| group.size == 1 }
                                       .transform_values(&:first)
      end

      # nil when +lects_dir+ holds no registry; +spine_dir+ may be absent.
      def self.load(lects_dir:, spine_dir:)
        lects = File.join(lects_dir, Nabu::Lects::LECTS_FILE)
        aliases = LanguageAliases.load(lects_dir)
        return nil unless aliases && File.file?(lects)

        new(aliases: aliases, anchors: (YAML.safe_load_file(lects) || {}).fetch("anchors", {}),
            languoids: Nabu::CldfSpine.read_glottolog(File.join(spine_dir.to_s, Nabu::CldfSpine::GLOTTOLOG_FILE)))
      end

      # The stored codes of +catalog+: passage languages per source and
      # dictionary shelf languages.
      def self.stored_codes(catalog)
        codes = []
        codes.concat(catalog[:source_stats_languages].distinct.select_map(:language)) \
          if catalog.table_exists?(:source_stats_languages)
        codes.concat(catalog[:dictionaries].distinct.select_map(:language)) if catalog.table_exists?(:dictionaries)
        codes.compact.uniq.sort
      end

      def findings(stored)
        stored = stored.to_set
        (two_letter_findings(stored) + twin_findings(stored)).sort_by { |finding| [finding.check, finding.code] }
      end

      private

      def two_letter_findings(stored)
        stored.filter_map do |code|
          next unless code.match?(TWO_LETTER)
          next if @anchors.key?(code) || @aliases.variants(code).size > 1

          Finding.new(check: :two_letter, code: code, anchor: nil, basis: nil)
        end
      end

      def twin_findings(stored)
        @anchors.filter_map do |anchor, entry|
          languoid = languoid_of(entry) or next
          iso = languoid.iso
          next if iso.nil? || iso == anchor || !stored.include?(iso) || @anchors.key?(iso)
          next if @aliases.same_language?(iso, anchor)

          Finding.new(check: :twin, code: iso, anchor: anchor, basis: languoid.id)
        end
      end

      def languoid_of(entry)
        return nil unless entry.is_a?(Hash)
        return @languoids[entry["glottocode"]] if entry["glottocode"]

        @by_name[entry["name"]]
      end
    end
  end
end
