# frozen_string_literal: true

require_relative "../model/validation"
require_relative "../store/indexer"

module Nabu
  module Query
    # The reader's side of the lemma layers (Store::LemmaLayers): a lemma
    # row carries the licence of the source that ASSERTED it. A row of the
    # passage's own source (layer_source_id NULL) is the passage's licence,
    # as always; a layer row's licence is the stricter of its layer's class
    # and its passage's — a non-commercial lemma on an open passage is
    # non-commercial, and an open lemma cannot open an nc passage.
    #
    # Every reader that filters or publishes lemma rows by licence decides
    # by that: under a licence filter (or a held-out list) the layer rows
    # whose layer class is not admitted are screened out at the index
    # (#condition), and a hit's licence is #row_class. `--license K` keeps
    # the hits whose licence IS K: a passage of class K with its own rows
    # or with layer rows no stricter than K (the catalog filter asks the
    # passage for K), and a passage of a LESS restricted class that a layer
    # of class K lemmatizes (#lift — the nc Pāli layer's lemma on the open
    # SuttaCentral text is an nc hit). A passage stricter than K is never
    # reached by K: a layer cannot loosen its passage.
    class LemmaLayers
      # Restriction order of the licence classes (the Validation list is
      # written least to most restricted); an unknown class sorts as the
      # most restricted.
      ORDER = Model::Validation::LICENSE_CLASSES

      def self.rank(klass) = ORDER.index(klass) || ORDER.size

      # The stricter of two classes (nil = absent).
      def self.stricter(own, layer)
        return own if layer.nil?
        return layer if own.nil?

        rank(layer) > rank(own) ? layer : own
      end

      # SQL: the row's licence class from the passage's (+own+) and the
      # layer source's (+layer+, NULL for an own row) class expressions.
      def self.class_expression(own, layer)
        rank = ->(expr) { Sequel.case(ORDER.each_with_index.to_h { |klass, index| [klass, index] }, ORDER.size, expr) }
        Sequel.case([[{ layer => nil }, own], [rank.call(layer) > rank.call(own), layer]], own)
      end

      def initialize(catalog:, fulltext:)
        @catalog = catalog
        @fulltext = fulltext
      end

      # { layer source id => licence class } for the layers this index
      # holds — {} when it holds none (the common case: one tiny read).
      def classes
        @classes ||= begin
          ids = @fulltext ? Store::LemmaLayers.layer_ids(@fulltext) : []
          ids.empty? ? {} : @catalog[:sources].where(id: ids).select_hash(:id, :license_class)
        end
      end

      def any? = !classes.empty?

      # The Sequel condition admitting the passage's own rows and the layer
      # rows a licence view admits — +license+ (exact class) and/or
      # +exclude+ (classes held out) — or nil when it screens nothing.
      def condition(license: nil, exclude: [])
        return nil if classes.empty? || (license.nil? && Array(exclude).empty?)

        allowed = classes.select do |_, klass|
          (license.nil? || self.class.rank(klass) <= self.class.rank(license)) && !exclude.include?(klass)
        end.keys
        return nil if allowed.size == classes.size

        column = Store::LemmaLayers::COLUMN
        Sequel.|({ column => nil }, { column => allowed })
      end

      # The view `--license +license+` adds beyond the passages of that
      # class: [the ids of the layers of exactly that class, the classes
      # less restricted than it] — the passages of those classes the layers
      # lemmatize are hits of class +license+. nil when no layer holds
      # that class (or nothing is less restricted).
      def lift(license)
        return nil if license.nil?

        ids = classes.select { |_, klass| klass == license }.keys
        lesser = ORDER.select { |klass| self.class.rank(klass) < self.class.rank(license) }
        ids.empty? || lesser.empty? ? nil : [ids, lesser]
      end

      # Narrow a passage_lemmas +dataset+ by #condition.
      def screen(dataset, license: nil, exclude: [])
        cond = condition(license: license, exclude: exclude)
        cond ? dataset.where(cond) : dataset
      end

      # A hit's licence: the passage's +own+ class, or the stricter of it
      # and the layer's when +layer_id+ names one.
      def row_class(own, layer_id)
        return own if layer_id.nil?

        self.class.stricter(own, classes.fetch(layer_id) { @catalog[:sources].where(id: layer_id).get(:license_class) })
      end
    end
  end
end
