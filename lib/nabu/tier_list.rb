# frozen_string_literal: true

require_relative "registry_tree"
require_relative "source_registry"
require_relative "text_quality"

module Nabu
  # Each source's index tier (architecture §5, "Index tiers") and
  # text-quality label (architecture §5, "Text quality") — what a search
  # lane and a hit's render need from the source registry, without parsing
  # the registry whole. Parsing the split registry's 800-odd YAML files
  # takes about 70 ms; every search lane reads the tier, so the split tree
  # is read here as text: each <slug>.yml holds exactly one entry
  # (RegistryTree's guards), and its `tier:` and `text_quality:` keys sit
  # at the entry's first indent — about 17 ms over the live tree. A
  # registry held in one file (a redirected tree, a test) is parsed as
  # SourceRegistry parses it. A source with no `tier:` key is core
  # (SourceRegistry's rule); one with no `text_quality:` key has no label.
  # test/tier_list_test.rb pins the light read against the full parse on
  # the real tree.
  #
  # .load reads a registry once per process (kept by path): a lane that
  # answers in a few milliseconds must not pay the read on every
  # question. A tier or a label changes only in the registry files; a
  # long-lived process (the assistant's server, `nabu server`) reads it at
  # its next start, as it reads the rest of the registry. .read always
  # reads.
  class TierList
    Entry = Data.define(:tier, :text_quality) do
      def initialize(text_quality: nil, **) = super
    end

    TIER_LINE = /^  tier:[ \t]*([a-z]+)/
    QUALITY_LINE = /^  text_quality:[ \t]*([a-z-]+)/

    def self.load(path)
      (@loaded ||= {})[path.to_s] ||= read(path)
    end

    def self.read(path)
      path = path.to_s
      return from_registry(path) unless File.directory?(path)

      tiers = {}
      qualities = {}
      RegistryTree.slug_files(path).each do |slug, file|
        text = File.read(file, encoding: "UTF-8")
        tiers[slug] = text[TIER_LINE, 1] || "core"
        quality = text[QUALITY_LINE, 1]
        qualities[slug] = TextQuality::VALUES.include?(quality) ? quality : nil
      end
      new(tiers, qualities)
    end

    def self.from_registry(path)
      registry = SourceRegistry.load(path)
      new(registry.slugs.to_h { |slug| [slug, registry[slug].tier || "core"] }, registry.text_qualities)
    end
    private_class_method :from_registry

    def initialize(tiers, qualities = {})
      @tiers = tiers
      @qualities = qualities
    end

    # The slugs of +tier+ ("core" or "print").
    def tier_slugs(tier)
      @tiers.select { |_slug, held| held == tier }.keys
    end

    # The entry of +slug+ (its tier and label), nil for an unknown slug.
    def [](slug)
      tier = @tiers[slug.to_s] or return nil
      Entry.new(tier: tier, text_quality: @qualities[slug.to_s])
    end

    # The text-quality label of +slug+, nil when it has none or is unknown.
    def text_quality(slug) = @qualities[slug.to_s]

    # { slug => label } for every source (nil = no label).
    def text_qualities = @qualities.dup

    # The catalogue filter for a reader's --quality / --min-quality
    # (TextQuality.filter): {} when neither is given.
    def quality_filter(quality: nil, min: nil)
      TextQuality.filter(TextQuality.wanted(quality: quality, min: min), @qualities)
    end
  end
end
