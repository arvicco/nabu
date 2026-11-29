# frozen_string_literal: true

require "test_helper"
require "nabu/ops/embed_backlog"

module Ops
  # Nabu::Ops::EmbedBacklog: the CHEAP census of what is unembedded in the
  # embed scope — counts only, off indexes (the per-source live passage
  # counts and the vectors' (model, urn) key), no passage text read. A
  # lower bound by construction: vector rows for urns outside the scope or
  # no longer live are subtracted too, and a stale vector counts as
  # embedded.
  class EmbedBacklogTest < Minitest::Test
    include StoreTestDB

    B = Nabu::Ops::EmbedBacklog

    def setup
      @db = store_test_db
    end

    def make_source(slug)
      Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: "TestAdapter", license_class: "nc")
    end

    def load(source, docs) = Nabu::Store::Loader.new(db: @db, source: source).load(docs)

    def document(urn, count)
      doc = Nabu::Document.new(urn: urn, title: urn, language: "grc", canonical_path: "#{urn}.xml", metadata: {})
      count.times do |i|
        doc << Nabu::Passage.new(urn: "#{urn}:#{i + 1}", sequence: i, language: "grc", text: "w #{i}",
                                 text_normalized: "w #{i}")
      end
      doc
    end

    def vectors_db(urns, model: Nabu::Embed::MODEL)
      vectors = Sequel.sqlite
      Nabu::Embed.ensure_schema!(vectors)
      urns.each do |urn|
        vectors[Nabu::Embed::VECTORS_TABLE].insert(model: model, urn: urn, language: "grc", text_sha: "x",
                                                   vec: Sequel.blob("v"))
      end
      vectors
    end

    def test_counts_the_scope_s_live_passages_minus_the_model_s_vectors
      load(make_source("core"), [document("u:a", 5)])
      load(make_source("other"), [document("u:o", 7)])
      vectors = vectors_db(%w[u:a:1 u:a:2], model: Nabu::Embed::MODEL)
      vectors[Nabu::Embed::VECTORS_TABLE].insert(model: "another-model", urn: "u:a:3", language: "grc",
                                                 text_sha: "x", vec: Sequel.blob("v"))

      count = B.count(catalog: @db, vectors: vectors, slugs: %w[core])
      assert_equal [5, 2, 3], [count.live, count.embedded, count.unembedded]
      assert_equal "source_aggregates", count.basis
    end

    def test_it_is_a_lower_bound_never_negative_and_needs_no_vectors_store
      load(make_source("core"), [document("u:a", 2)])
      vectors = vectors_db(%w[u:a:1 u:a:2 u:gone:1])
      assert_equal 0, B.count(catalog: @db, vectors: vectors, slugs: %w[core]).unembedded
      assert_equal 2, B.count(catalog: @db, vectors: nil, slugs: %w[core]).unembedded
    end

    def test_a_catalog_without_the_aggregates_table_counts_off_the_passages_index
      load(make_source("core"), [document("u:a", 4)])
      @db.drop_table(Nabu::Store::SourceAggregates::TABLE)
      count = B.count(catalog: @db, vectors: nil, slugs: %w[core])
      assert_equal [4, "passages"], [count.unembedded, count.basis]
    end
  end
end
