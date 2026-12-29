# frozen_string_literal: true

require "test_helper"
require "logger"

module Query
  # Nabu::Query::NameTexts — the texts a name card lists, each once under
  # the edition a reader cites. A very common name is held by tens of
  # thousands of passages in sources no same-sentence link touches; the
  # link table is read for the passages of the linked sources only, not
  # slice by slice for every passage of the card.
  class NameTextsTest < Minitest::Test
    include StoreTestDB

    MANY = 10_000

    def setup
      @catalog = store_test_db
      @perseus = source("perseus-greek")
      @proiel = source("proiel")
      @eebo = source("eebo-tcp")
      @edition = document(@perseus, "urn:cts:greekLit:tlg0016.tlg001.perseus-grc2")
      @treebank = document(@proiel, "urn:nabu:proiel:hdt")
      @print = document(@eebo, "urn:nabu:eebo-tcp:A1")
      @cited = passage(@edition, 1)
      @copy = passage(@treebank, 1)
      work = @catalog[:works].insert(key: "cts:tlg0016.tlg001", title: "Historiae", language: "grc",
                                     identifiers: "[]", names: "", documents: 1)
      @catalog[:work_documents].insert(work_id: work, document_id: @edition.id, role: "edition", basis: "cts")
      [[@cited, @perseus], [@copy, @proiel]].each do |row, holder|
        @catalog[:same_sentence_links].insert(passage_id: row.id, source_id: holder.id, language: "grc",
                                              group_key: "k1", words: 6, gold_lemmas: 6, linked: true,
                                              counted: row == @cited)
      end
    end

    # The treebank's copy still folds under the citable edition, the
    # print text stands alone, and the link table is read a fixed number
    # of times however many passages of unlinked sources the card holds.
    def test_the_link_table_is_read_for_the_linked_sources_only
      printed = Array.new(MANY) { |index| { id: 1_000_000 + index, document_id: @print.id, source: "eebo-tcp" } }
      rows = [row(@cited, "perseus-greek"), row(@copy, "proiel")] + printed
      statements = logged { @result = Nabu::Query::NameTexts.texts(@catalog, rows, rows, limit: 10) }

      texts, total = @result
      shown = texts.map { |text| [text.document_id, text.passages, text.others] }
      assert_equal [[@print.id, MANY, 0], [@edition.id, 1, 1]], shown
      assert_equal 2, total
      lookups = statements.grep(/FROM `same_sentence_links` WHERE \(\(`passage_id` IN/)
      assert_equal 1, lookups.size, "the link table read slice by slice:\n#{statements.join("\n")}"
      refute_match(/1000000/, lookups.first, "a print passage looked up in the link table")
    end

    private

    def logged
      statements = []
      logger = Logger.new(nil)
      logger.define_singleton_method(:info) { |msg = nil| statements << msg.to_s if msg.to_s.include?("SELECT") }
      @catalog.loggers << logger
      yield
      statements
    ensure
      @catalog.loggers.delete(logger)
    end

    def row(passage, slug) = { id: passage.id, document_id: passage.document_id, source: slug }

    def source(slug)
      Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: "T", license_class: "attribution")
    end

    def document(source, urn)
      Nabu::Store::Document.create(source_id: source.id, urn: urn, title: "Histories", language: "grc",
                                   content_sha256: urn, revision: 1)
    end

    def passage(document, sequence)
      Nabu::Store::Passage.create(document_id: document.id, urn: "#{document.urn}:#{sequence}", sequence: sequence,
                                  language: "grc", text: "Κροῖσος ἦν Λυδὸς μὲν γένος",
                                  text_normalized: "κροισος ην λυδος μεν γενος", annotations_json: "{}",
                                  content_sha_raw: "x", revision: 1)
    end
  end
end
