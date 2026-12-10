# frozen_string_literal: true

require_relative "../../errors"

module Nabu
  module Ops
    module Reconstruction
      # The SCOPE of a partial box transfer: which part of the one full
      # reference record a copy carries, a check re-digests and a verify
      # compares. ONE full reference manifest stays the truth; a scope only
      # narrows what is looked at, so a correct partial copy reads correct
      # — never "broken because the rest is missing".
      #
      # A scope is a comma-separated list of tokens, each one of:
      #   * a PATH CLASS — a kind of backup-set path (BackupSet::Entry#kind):
      #       instance  local/, the instance (rulings, grants, shelves,
      #                 the ledger, run cards and approvals)
      #       vectors   db/vectors.sqlite3
      #       crawls    every paced-crawl source's tree
      #       manual    every manual-drop source's tree
      #       huge      every tree whose last re-sync measured past the
      #                 threshold
      #       attics    every carried .attic/ subtree
      #       notes     the checkout's working notes (.docs/), when present
      #   * a source SLUG — that source's tree (whole, or its attic);
      #   * a desk (axis) or functional-set name — its member slugs.
      # The path-class words are reserved: they are matched first.
      class Scope
        CLASSES = %w[instance vectors crawls manual huge attics notes].freeze

        attr_reader :slugs, :classes, :text

        def self.parse(text, registry:)
          tokens = text.to_s.split(/[\s,]+/).reject(&:empty?)
          raise ValidationError, "an empty scope names nothing — give slugs, desks or #{CLASSES.join(', ')}" if
            tokens.empty?

          slugs = Set.new
          classes = Set.new
          tokens.each do |token|
            if CLASSES.include?(token) then classes << token
            elsif registry[token] then slugs << token
            elsif (members = desk_members(registry, token)).any? then slugs.merge(members)
            else
              raise ValidationError, "scope: #{token.inspect} is not a source, a desk or a path class " \
                                     "(#{CLASSES.join(', ')})"
            end
          end
          new(slugs: slugs, classes: classes, text: tokens.join(","))
        end

        # A reference-manifest tree row's path class and source: its own
        # tags, else read off a record that predates them by its path
        # (local → instance, …/vectors.sqlite3 → vectors, .docs → notes,
        # canonical/<slug>/.attic → attics, canonical/<slug> → that source,
        # class unknown).
        def self.tree_tag(tree)
          path = tree["path"].to_s
          kind = tree["kind"]
          source = tree["source"]
          kind ||= "instance" if path == "local"
          kind ||= "vectors" if File.basename(path) == "vectors.sqlite3"
          kind ||= "notes" if path == ".docs"
          if (match = path.match(%r{\Acanonical/([^/]+)(/\.attic)?\z}))
            source ||= match[1]
            kind ||= "attics" if match[2]
          end
          { kind: kind, source: source }
        end

        # slug → the path classes of its carried trees in a manifest.
        def self.source_kinds(manifest)
          Array(manifest["trees"]).each_with_object(Hash.new { |hash, key| hash[key] = [] }) do |tree, kinds|
            tag = tree_tag(tree)
            kinds[tag[:source]] << tag[:kind] if tag[:source] && tag[:kind]
          end
        end

        def self.desk_members(registry, name)
          return registry.functional_set_members(name) if registry.functional_set?(name)

          registry.axis_members(name)
        end
        private_class_method :desk_members

        def initialize(slugs:, classes:, text:)
          @slugs = slugs.to_set.freeze
          @classes = classes.to_set.freeze
          @text = text
        end

        # Does the scope take a backup-set path of +kind+ belonging to
        # +source+ (nil for the instance and the vectors)?
        def tree?(kind:, source: nil)
          classes.include?(kind.to_s) || (!source.nil? && slugs.include?(source))
        end

        # Does the scope take source +slug+, whose carried paths are of
        # +kinds+ (none for a re-synced source)?
        def source?(slug, kinds = [])
          slugs.include?(slug) || kinds.any? { |kind| classes.include?(kind.to_s) }
        end

        def to_s = text
      end
    end
  end
end
