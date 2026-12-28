# frozen_string_literal: true

require_relative "registry_tree"
require_relative "source_registry"

module Nabu
  # Each source's index tier (architecture §5, "Index tiers") — what a
  # search lane needs from the source registry to read one tier, without
  # parsing the registry whole. Parsing the split registry's 800-odd YAML
  # files takes about 70 ms; every search lane reads the tier, so the
  # split tree is read here as text: each <slug>.yml holds exactly one
  # entry (RegistryTree's guards), and its `tier:` key sits at the entry's
  # first indent — about 17 ms over the live tree. A registry held in one
  # file (a redirected tree, a test) is parsed as SourceRegistry parses it.
  # A source with no `tier:` key is core (SourceRegistry's rule).
  # test/tier_list_test.rb pins the light read against the full parse on
  # the real tree.
  #
  # .load reads a registry once per process (kept by path): a lane that
  # answers in a few milliseconds must not pay the read on every
  # question. A tier changes only on a ruling, written into the registry
  # files; a long-lived process (the assistant's server, `nabu server`)
  # reads it at its next start, as it reads the rest of the registry.
  # .read always reads.
  class TierList
    Entry = Data.define(:tier)

    TIER_LINE = /^  tier:[ \t]*([a-z]+)/

    def self.load(path)
      (@loaded ||= {})[path.to_s] ||= read(path)
    end

    def self.read(path)
      path = path.to_s
      return new(from_registry(path)) unless File.directory?(path)

      tiers = RegistryTree.slug_files(path).to_h do |slug, file|
        [slug, File.read(file, encoding: "UTF-8")[TIER_LINE, 1] || "core"]
      end
      new(tiers)
    end

    def self.from_registry(path)
      registry = SourceRegistry.load(path)
      registry.slugs.to_h { |slug| [slug, registry[slug].tier || "core"] }
    end
    private_class_method :from_registry

    def initialize(tiers)
      @tiers = tiers
    end

    # The slugs of +tier+ ("core" or "print").
    def tier_slugs(tier)
      @tiers.select { |_slug, held| held == tier }.keys
    end

    # The entry of +slug+ (its tier), nil for an unknown slug.
    def [](slug)
      tier = @tiers[slug.to_s] or return nil
      Entry.new(tier: tier)
    end
  end
end
