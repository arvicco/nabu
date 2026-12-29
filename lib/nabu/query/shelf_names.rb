# frozen_string_literal: true

require "yaml"
require "did_you_mean"
require_relative "../errors"

module Nabu
  module Query
    # The names a reader types for a shelf, resolved to what the catalog
    # files it under. A dictionary is addressed in its own urns
    # (urn:nabu:dict:lsj:…) by its dictionary slug, while the shelf that
    # holds it has a source slug (lexica); readers type neither exactly
    # ("LSJ", "Lewis & Short", "L&S"). Resolution, first match wins:
    #
    #   1. a source slug, exactly;
    #   2. a dictionary slug, exactly (→ its source + that dictionary);
    #   3. a declared override (the alias file's overrides section) whose
    #      target is held — a name readers use for one shelf although it
    #      folds onto another's slug ("BDB" for the full lexicon, while
    #      the slug bdb is the outline); the exact slug of step 2 still
    #      names the shelf it is;
    #   4. a source or dictionary slug up to case, accents and
    #      punctuation (#fold);
    #   5. a declared alias (config/dictionary_aliases.yml, one reasoned
    #      line each) whose target is held.
    #
    # A source and its own same-named dictionary (bailly/bailly) resolve
    # as the source. A folded key shared by two different shelves is
    # ambiguous and resolves to nothing. An unknown name is answered with
    # its three nearest real names (#unknown_message), never the whole
    # library: the error a reader or an assistant reads stays one line.
    #
    # Read-only over the catalog's sources/dictionaries tables (two small
    # indexed reads on the exact path; the fold map is built only when
    # the exact names miss).
    class ShelfNames
      DEFAULT_ALIASES_PATH = File.expand_path("../../../config/dictionary_aliases.yml", __dir__)
      # const: how many near names an unknown name is answered with — enough
      # to catch a slip, few enough that the error stays one line
      NEAREST = 3

      # +source+ the source slug; +dictionary+ the dictionary slug when the
      # name named one dictionary (nil for a whole source); +title+ that
      # dictionary's title.
      Resolution = Data.define(:source, :dictionary, :title) do
        def dictionary? = !dictionary.nil?

        # The canonical name of what was resolved.
        def name = dictionary || source
      end

      # Case, accents and punctuation away: "Lewis & Short" and
      # "lewis-short" both fold to "lewisshort", "Littré" to "littre".
      def self.fold(name)
        name.to_s.unicode_normalize(:nfkd).gsub(/\p{Mn}/, "").downcase.gsub(/[^\p{L}\p{N}]/, "")
      end

      # {folded alias => target slug} from the alias file.
      def self.load_aliases(path = DEFAULT_ALIASES_PATH)
        raw = YAML.safe_load_file(path) || {}
        alias_table(raw.fetch("aliases", {}) || {})
      end

      # The project's alias table, loaded once per process.
      def self.default_aliases
        @default_aliases ||= load_aliases
      end

      # {folded name => target slug} from the alias file's overrides
      # section: names that win over the held name they fold to.
      def self.load_overrides(path = DEFAULT_ALIASES_PATH)
        raw = YAML.safe_load_file(path) || {}
        alias_table(raw.fetch("overrides", {}) || {})
      end

      # The project's override table, loaded once per process.
      def self.default_overrides
        @default_overrides ||= load_overrides
      end

      # Validates a {alias => target} hash into {folded alias => target}:
      # an empty target, or two aliases folding to one key, is a load error.
      def self.alias_table(pairs)
        pairs.each_with_object({}) do |(name, target), table|
          key = fold(name)
          target = target.to_s.strip
          raise ValidationError, "dictionary alias #{name.inspect}: no target slug" if key.empty? || target.empty?
          if table.key?(key)
            raise ValidationError, "dictionary alias #{name.inspect} folds onto an earlier alias (#{key.inspect})"
          end

          table[key] = target
        end
      end

      def initialize(catalog:, aliases: self.class.default_aliases, overrides: self.class.default_overrides)
        @catalog = catalog
        @aliases = aliases
        @overrides = overrides
      end

      # A Resolution for +name+, or nil when nothing held answers to it.
      def resolve(name)
        name = name.to_s.strip
        return nil if name.empty?

        exact(name) || overridden(name) || folded(name) || aliased(name)
      end

      # The slug a dictionary filter takes for +name+ (Query::Define's
      # +dictionary:+ — a dictionary slug, or a source slug for every
      # dictionary of that shelf); raises ValidationError with the nearest
      # names when nothing held answers to it.
      def scope_slug!(name)
        found = resolve(name)
        raise ValidationError, unknown_message(name, noun: "dictionary") unless found

        found.name
      end

      # The +count+ held names nearest +name+ (sources and dictionaries, or
      # only the +kinds+ asked for): a name that starts with the folded
      # query (or that the query starts with) first, then one containing
      # it, then by edit distance; aliases count as their target's name.
      def nearest(name, count: NEAREST, kinds: %i[source dictionary])
        key = self.class.fold(name)
        ranked = candidates(kinds).map do |folded, real|
          [nearness_tier(key, folded), DidYouMean::Levenshtein.distance(key, folded), real.length, real]
        end
        ranked.sort.map(&:last).uniq.first(count)
      end

      # The one-line answer to an unknown +name+: its nearest real names
      # and where the full list lives.
      def unknown_message(name, noun: "source", kinds: %i[source dictionary])
        near = nearest(name, kinds: kinds)
        held = @catalog[:sources].count
        tail = "nabu list names all #{held} sources"
        return "unknown #{noun} #{name.inspect} — #{tail}" if near.empty?

        "unknown #{noun} #{name.inspect} — nearest: #{near.join(', ')} (#{tail})"
      end

      private

      def exact(name)
        return Resolution.new(source: name, dictionary: nil, title: nil) if @catalog[:sources].where(slug: name).any?

        dictionary_resolution(@catalog[:dictionaries].where(slug: name).first)
      end

      def folded(name)
        found = fold_map[self.class.fold(name)]
        found&.size == 1 ? found.first : nil
      end

      def aliased(name)
        target = @aliases[self.class.fold(name)]
        target && exact(target)
      end

      def overridden(name)
        target = @overrides[self.class.fold(name)]
        target && exact(target)
      end

      def dictionary_resolution(dict)
        return nil unless dict

        source = @catalog[:sources].where(id: dict.fetch(:source_id)).get(:slug)
        return Resolution.new(source: source, dictionary: nil, title: nil) if source == dict.fetch(:slug)

        Resolution.new(source: source, dictionary: dict.fetch(:slug), title: dict.fetch(:title))
      end

      # {folded name => [Resolution…]} over every held source and
      # dictionary (a dictionary named like its own source folds once).
      def fold_map
        @fold_map ||= begin
          map = Hash.new { |hash, key| hash[key] = [] }
          source_slugs.each_value do |slug|
            map[self.class.fold(slug)] << Resolution.new(source: slug, dictionary: nil, title: nil)
          end
          dictionaries.each do |dict|
            source = source_slugs.fetch(dict.fetch(:source_id))
            next if source == dict.fetch(:slug)

            map[self.class.fold(dict.fetch(:slug))] <<
              Resolution.new(source: source, dictionary: dict.fetch(:slug), title: dict.fetch(:title))
          end
          map.transform_values(&:uniq)
        end
      end

      # [[folded, real name]…] the near-name ranking compares against.
      def candidates(kinds)
        names = []
        names.concat(source_slugs.values) if kinds.include?(:source)
        names.concat(dictionaries.map { |dict| dict.fetch(:slug) }) if kinds.include?(:dictionary)
        held = names.to_set
        pairs = names.uniq.map { |real| [self.class.fold(real), real] }
        @aliases.each { |key, target| pairs << [key, target] if held.include?(target) }
        pairs
      end

      def nearness_tier(key, folded)
        # The reverse direction (the typed name runs past a held one)
        # only for held names of three letters or more: "ls" is a prefix
        # of too much to mean anything.
        return 0 if folded.start_with?(key) || (folded.length >= 3 && key.start_with?(folded))
        return 1 if folded.include?(key) || (folded.length >= 3 && key.include?(folded))

        2
      end

      def source_slugs
        @source_slugs ||= @catalog[:sources].select_hash(:id, :slug)
      end

      def dictionaries
        @dictionaries ||= @catalog[:dictionaries].select(:source_id, :slug, :title).all
      end
    end
  end
end
