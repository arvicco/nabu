# frozen_string_literal: true

require "test_helper"
require "tmpdir"

module Query
  # Nabu::Query::BookOrder: the canonical book order the verse hub
  # (config/alignments.yml) already holds for editions minted one document
  # per book. Each witness registers its books in its own tradition's
  # order; that order is what a filter-first walk follows instead of the
  # alphabetical order of the books' sigla.
  class BookOrderTest < Minitest::Test
    REGISTRY = <<~YAML
      nt:
        witnesses:
          - label: Vulgate
            extractor: cts-verse
            documents:
              MATT: urn:nabu:vulgate:mt
              MARK: urn:nabu:vulgate:mc
      ot:
        witnesses:
          - label: Peshitta
            extractor: cts-verse
            documents:
              GEN: urn:nabu:peshitta:gn
              EXO: urn:nabu:peshitta:ex
              AMO: urn:nabu:peshitta:am
          - label: Vulgate
            extractor: cts-verse
            documents:
              GEN: urn:nabu:vulgate:gn
              MAL: urn:nabu:vulgate:ml
          - document: urn:nabu:proiel:greek-nt
      psalms:
        witnesses:
          - label: Peshitta
            extractor: cts-verse
            documents:
              PSA: urn:nabu:peshitta:ps
    YAML

    def order
      Dir.mktmpdir do |dir|
        path = File.join(dir, "alignments.yml")
        File.write(path, REGISTRY)
        return Nabu::Query::BookOrder.load(path)
      end
    end

    def test_a_witness_walks_its_books_in_registry_order_not_by_siglum
      book_order = order
      ranks = %w[gn ex am].map { |siglum| book_order.rank("urn:nabu:peshitta:#{siglum}") }
      assert_equal ranks.sort, ranks, "Genesis, Exodus, Amos — the order the hub registers them"
      assert_operator book_order.rank("urn:nabu:peshitta:gn"), :<, book_order.rank("urn:nabu:peshitta:am"),
                      "gn sorts after am alphabetically; the hub puts Genesis first"
    end

    def test_the_old_testament_precedes_the_psalms_work_and_the_new_testament
      book_order = order
      assert_operator book_order.rank("urn:nabu:vulgate:ml"), :<, book_order.rank("urn:nabu:vulgate:mt"),
                      "a whole Bible walks the Old Testament before the New, whatever the registry's order"
      assert_operator book_order.rank("urn:nabu:peshitta:am"), :<, book_order.rank("urn:nabu:peshitta:ps")
    end

    def test_a_document_the_hub_does_not_name_has_no_rank
      book_order = order
      assert_nil book_order.rank("urn:nabu:peshitta:rg1")
      assert_nil book_order.rank("urn:nabu:proiel:greek-nt"), "a single-document witness orders nothing"
    end

    def test_the_sources_it_orders_are_those_of_per_book_witnesses
      assert_equal %w[peshitta vulgate], order.sources.to_a.sort
    end

    def test_a_missing_registry_orders_nothing
      book_order = Nabu::Query::BookOrder.load("/nonexistent/alignments.yml")
      assert_empty book_order.sources
      assert_nil book_order.rank("urn:nabu:peshitta:gn")
    end
  end
end
