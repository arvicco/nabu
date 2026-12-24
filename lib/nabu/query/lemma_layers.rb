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
    # (#condition), and a hit's licence is #row_class. Conservative by
    # construction: under `--license K` a layer row is shown only where its
    # layer's class is K and its passage's is K too (the catalog filter);
    # an nc layer row on an open passage is therefore reached by the
    # unfiltered view, not by `--license nc`.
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

        allowed = classes.select { |_, klass| (license.nil? || klass == license) && !exclude.include?(klass) }.keys
        return nil if allowed.size == classes.size

        column = Store::LemmaLayers::COLUMN
        Sequel.|({ column => nil }, { column => allowed })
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
