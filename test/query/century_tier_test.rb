# frozen_string_literal: true

require "test_helper"

module Query
  # `vocab --by-century` by index tier (architecture §5, "Index tiers"):
  # the dated documents counted are the tier's — a document's tier is its
  # source's — and the core and print histograms add up to the whole.
  class CenturyTierTest < Minitest::Test
    include StoreTestDB

    PRINT = %w[books].freeze

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      seed("poems", "urn:a", "arma virumque", -30, -19)
      seed("poems", "urn:b", "arma dei", 1450, 1460)
      seed("books", "urn:c", "arma and the man", 1620, 1630)
      seed("books", "urn:d", "of arms", 1650, 1650)
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
    end

    def teardown
      @fulltext.disconnect
    end

    def seed(slug, urn, text, not_before, not_after)
      source = @catalog[:sources].where(slug: slug).get(:id) ||
               @catalog[:sources].insert(slug: slug, name: slug, adapter_class: "T", license_class: "open")
      doc = @catalog[:documents].insert(source_id: source, urn: urn, title: urn, language: "lat",
                                        content_sha256: urn, revision: 1, withdrawn: false)
      @catalog[:passages].insert(document_id: doc, urn: "#{urn}:1", sequence: 1, language: "lat", text: text,
                                 text_normalized: text, content_sha_raw: "#{urn}p", revision: 1, withdrawn: false)
      @catalog[:document_axes].insert(document_id: doc, not_before: not_before, not_after: not_after,
                                      precision: "x", axis_source: "hgv")
    end

    def histogram(tier, **)
      scope = Nabu::Query::TierScope.resolve(tier: tier, print_slugs: PRINT)
      result = Nabu::Query::Century.new(catalog: @catalog, fulltext: @fulltext).run(tier: scope, **)
      result.buckets.to_h { |bucket| [bucket.label, bucket.documents] }
    end

    def test_the_dated_corpus_by_tier
      assert_equal({ "1st c. BCE" => 1, "15th c. CE" => 1 }, histogram("core"))
      assert_equal({ "17th c. CE" => 2 }, histogram("print"))
      assert_equal 4, histogram("all").values.sum
    end

    def test_a_word_by_tier_adds_up_to_the_whole
      core = histogram("core", query: "arma")
      print = histogram("print", query: "arma")
      all = histogram("all", query: "arma")
      assert_equal({ "1st c. BCE" => 1, "15th c. CE" => 1 }, core)
      assert_equal({ "17th c. CE" => 1 }, print)
      assert_equal all, core.merge(print) { |_century, left, right| left + right }
    end
  end
end
