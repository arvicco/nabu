# frozen_string_literal: true

require "test_helper"
require "tmpdir"

module Query
  # `vocab --by-century --lang got`: Wright's Grammar of the Gothic
  # Language (1910, written in English, filed got + eng, a grammar on the
  # kind axis) is no Gothic text of the twentieth century. A modern
  # reference work about the language, written in another, is left out of
  # the language's diachrony — its documents, its words and its words in
  # the denominator — and the result says how many were left out. An
  # ancient bilingual glossary and a grammar written in the language it
  # describes stay.
  class CenturyReferenceWorksTest < Minitest::Test
    include StoreTestDB

    def setup
      @dir = Dir.mktmpdir("nabu-century-reference")
      @fulltext_path = File.join(@dir, "fulltext.sqlite3")
      @catalog = store_test_db
      @source = Nabu::Store::Source.create(slug: "p", name: "P", adapter_class: "T", license_class: "open")
      seed("urn:bible", ["jah qaþ imma jah", "jah gaggiþ"], 350, 380, kind: "scripture")
      seed("urn:wright", ["jah and, also: jah is the common conjunction"], 1910, 1910,
           kind: "lexical/grammar", languages: %w[got eng])
      seed("urn:glossary", ["jah"], 550, 560, kind: "lexical/glossary", languages: %w[got lat])
      seed("urn:skeireins", ["jah þata qaþ"], 1910, 1910, kind: "lexical/grammar", languages: %w[got])
      index!
    end

    def teardown
      @fulltext&.disconnect
      @catalog.disconnect
      FileUtils.rm_rf(@dir)
    end

    def seed(urn, texts, not_before, not_after, kind:, languages: %w[got])
      doc = Nabu::Store::Document.create(source_id: @source.id, urn: urn, title: urn, language: "got",
                                         content_sha256: urn, revision: 1, withdrawn: false)
      texts.each_with_index do |text, i|
        Nabu::Store::Passage.create(
          document_id: doc.id, urn: "#{urn}:#{i + 1}", sequence: i + 1, language: "got",
          text: text, text_normalized: Nabu::Normalize.search_form(text, language: "got"),
          content_sha_raw: "#{urn}#{i}", revision: 1, withdrawn: false
        )
      end
      @catalog[:document_axes].insert(document_id: doc.id, not_before: not_before, not_after: not_after,
                                      precision: "x", axis_source: "t")
      @catalog[:document_facets].insert(document_id: doc.id, facet: "kind", value: kind)
      languages.each { |code| @catalog[:document_facets].insert(document_id: doc.id, facet: "language", value: code) }
    end

    def index!
      fulltext = Nabu::Store.connect_fulltext(@fulltext_path)
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: fulltext)
      fulltext.disconnect
      Nabu::Store::CenturyWords.rebuild!(catalog: @catalog, fulltext_path: @fulltext_path)
      @fulltext = Nabu::Store.connect_fulltext(@fulltext_path)
    end

    def run_century(**) = Nabu::Query::Century.new(catalog: @catalog, fulltext: @fulltext).run(**)

    def test_a_modern_reference_work_in_another_language_is_left_out_and_counted
      result = run_century(query: "jah", lang: "got")
      assert_equal(["4th c. CE", "6th c. CE", "20th c. CE"], result.buckets.map(&:label))
      twentieth = result.buckets.last
      assert_equal 1, twentieth.documents, "the grammar written in Gothic stays; Wright's is left out"
      assert_equal 1, twentieth.words, "the jah of the grammar written in Gothic"
      assert_equal 3, twentieth.denominator, "Wright's words are out of the denominator too"
      assert_equal 1, result.reference_works
    end

    def test_the_dated_histogram_leaves_it_out_too
      result = run_century(lang: "got")
      assert_equal 3, result.total_documents
      assert_equal 1, result.reference_works
    end

    def test_without_a_language_nothing_is_left_out
      result = run_century(query: "jah")
      assert_equal 0, result.reference_works
      assert_equal 4, result.total_documents
    end
  end
end
