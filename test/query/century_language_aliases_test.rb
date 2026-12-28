# frozen_string_literal: true

require "test_helper"
require "tmpdir"

module Query
  # `vocab --by-century` folds the language asked through the reader's
  # alias table (Query::LanguageAliases), as search does: the three TCP
  # libraries file their texts as `en` and the Wellcome shelf as `eng`, so
  # `--lang eng` read almost only Wellcome. Every read the lane makes —
  # the dated documents, the words counted, the denominator and the terms
  # counted ahead — takes every code of the language; `en` and `eng` give
  # one answer.
  class CenturyLanguageAliasesTest < Minitest::Test
    include StoreTestDB

    def setup
      @dir = Dir.mktmpdir("nabu-century-aliases")
      @fulltext_path = File.join(@dir, "fulltext.sqlite3")
      @catalog = store_test_db
      @source = Nabu::Store::Source.create(slug: "p", name: "P", adapter_class: "T", license_class: "open")
    end

    def teardown
      @fulltext&.disconnect
      @catalog.disconnect
      FileUtils.rm_rf(@dir)
    end

    def seed(urn, texts, year, language:)
      doc = Nabu::Store::Document.create(source_id: @source.id, urn: urn, title: urn, language: language,
                                         content_sha256: urn, revision: 1, withdrawn: false)
      texts.each_with_index do |text, i|
        Nabu::Store::Passage.create(
          document_id: doc.id, urn: "#{urn}:#{i + 1}", sequence: i + 1, language: language,
          text: text, text_normalized: Nabu::Normalize.search_form(text, language: language),
          content_sha_raw: "#{urn}#{i}", revision: 1, withdrawn: false
        )
      end
      @catalog[:document_axes].insert(document_id: doc.id, not_before: year, not_after: year,
                                      precision: "x", axis_source: "hgv")
    end

    def corpus
      seed("urn:tcp:a", ["nasty brutish and short", "the life of man"], 1651, language: "en")
      seed("urn:tcp:b", ["a brutish beast", "brutish brutish"], 1605, language: "en")
      seed("urn:wellcome:a", ["brutish humours of the body"], 1660, language: "eng")
      seed("urn:lat:a", ["brutish non est verbum"], 1650, language: "lat")
    end

    def index!
      fulltext = Nabu::Store.connect_fulltext(@fulltext_path)
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: fulltext)
      fulltext.disconnect
      Nabu::Store::CenturyWords.rebuild!(catalog: @catalog, fulltext_path: @fulltext_path)
      @fulltext = Nabu::Store.connect_fulltext(@fulltext_path)
    end

    def century(lang, query: "brutish")
      result = Nabu::Query::Century.new(catalog: @catalog, fulltext: @fulltext).run(query: query, lang: lang)
      result.buckets.map { |bucket| [bucket.label, bucket.documents, bucket.words, bucket.denominator] }
    end

    def test_the_codes_of_one_language_give_one_answer_counted_now
      corpus
      index!
      expected = [["17th c. CE", 3, 5, 18]]
      assert_equal expected, century("eng")
      assert_equal expected, century("en")
    end

    def test_the_dated_documents_alone_fold_too
      corpus
      index!
      assert_equal [["17th c. CE", 3, nil, nil]], century("eng", query: nil)
    end

    def test_the_terms_counted_ahead_fold_too
      corpus
      index!
      counts = { @source.id => [@catalog[:documents].count, @catalog[:passages].count] }
      Nabu::Store::SourceAggregates.set_counts!(@catalog, counts)
      Nabu::Store::SourceAggregates.index_rebuilt!(@catalog)
      Nabu::Store::CenturyTermWords.rebuild!(catalog: @catalog, fulltext_path: @fulltext_path, floor: 1,
                                             sample_step: 1)
      @catalog[Nabu::Store::CenturyTermWords::TABLE].where(term: "brutish", document_language: "en")
                                                    .update(words: 100)

      assert_equal [["17th c. CE", 3, 101, 18]], century("eng")
      assert_equal century("eng"), century("en")
    end
  end
end
