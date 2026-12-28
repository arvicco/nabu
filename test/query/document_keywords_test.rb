# frozen_string_literal: true

require "test_helper"
require "tmpdir"

module Query
  # Keywords of documents against documents (Query::DocumentKeywords), and
  # the lemmas of an edition with no lemma layer read in another edition
  # of the same book (Query::LemmaWitness, through the alignment registry).
  class DocumentKeywordsTest < Minitest::Test
    include StoreTestDB

    REGISTRY = <<~YAML
      nt:
        title: New Testament
        witnesses:
          - label: plain
            extractor: cts-verse
            documents:
              JOHN: urn:nabu:plain:john
              MARK: urn:nabu:plain:mark
          - label: tagged
            extractor: cts-verse
            documents:
              JOHN: urn:nabu:tagged:john
              MARK: urn:nabu:tagged:mark
    YAML

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      @dir = Dir.mktmpdir("nabu-doc-keywords")
      path = File.join(@dir, "alignments.yml")
      File.write(path, REGISTRY)
      @registry = Nabu::AlignmentRegistry.load(path)
      seed
    end

    def teardown
      @fulltext.disconnect
      FileUtils.rm_rf(@dir)
    end

    # John: πιστεύω in six of eight verses; Mark: in one of eight. The
    # plain edition holds the same words with no lemma.
    def seed
      { "plain" => false, "tagged" => true }.each do |slug, lemmas|
        source = Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: "X", license_class: "open")
        { "john" => 6, "mark" => 1 }.each do |book, believing|
          doc = Nabu::Store::Document.create(source_id: source.id, urn: "urn:nabu:#{slug}:#{book}", title: book,
                                             language: "grc", content_sha256: "x", revision: 1)
          8.times do |i|
            words = i < believing ? %w[πιστεύω λόγος] : %w[ἔρχομαι λόγος]
            passage(doc, i + 1, words, lemmas)
          end
        end
      end
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
    end

    def passage(doc, sequence, words, lemmas)
      annotations = lemmas ? { "tokens" => words.map { |word| { "lemma" => word, "form" => word } } } : {}
      Nabu::Store::Passage.create(document_id: doc.id, urn: "#{doc.urn}:1.#{sequence}", sequence: sequence,
                                  language: "grc", text: words.join(" "),
                                  text_normalized: Nabu::Normalize.search_form(words.join(" "), language: "grc"),
                                  annotations_json: JSON.generate(annotations), content_sha_raw: "x", revision: 1)
    end

    def keywords(alignments: @registry)
      Nabu::Query::DocumentKeywords.new(catalog: @catalog, fulltext: @fulltext, alignments: alignments)
    end

    def test_the_witness_of_the_same_book_that_carries_lemmas
      witness = Nabu::Query::LemmaWitness.new(catalog: @catalog, fulltext: @fulltext, registry: @registry)
      assert_equal Nabu::Query::LemmaWitness::Choice.new(urn: "urn:nabu:tagged:john", label: "tagged"),
                   witness.find("urn:nabu:plain:john")
      refute witness.lemmatized?("urn:nabu:plain:john")
      assert_nil witness.find("urn:nabu:tagged:john"), "a lemmatized edition needs no other"
    end

    # Read in the tagged edition: πιστεύω 6 of 16 attestations against 1 of
    # 16, in lemmas, and the answer names the edition that gave them.
    def test_lemmas_are_read_in_the_same_book_of_a_lemmatized_edition
      result = keywords.run(of: ["urn:nabu:plain:john"], against: ["urn:nabu:plain:mark"], min: 1)
      assert_equal %i[ok attestations], [result.status, result.unit]
      row = result.rows.first
      assert_equal ["πιστεύω", 6, 1], [row.lemma, row.count_a, row.count_b]
      assert_equal({ "urn:nabu:plain:john" => Nabu::Query::LemmaWitness::Choice.new(urn: "urn:nabu:tagged:john",
                                                                                    label: "tagged"),
                     "urn:nabu:plain:mark" => Nabu::Query::LemmaWitness::Choice.new(urn: "urn:nabu:tagged:mark",
                                                                                    label: "tagged") },
                   result.lemmas_from)
    end

    # The assistant's record: the same rows, the measures named, the
    # edition that gave the lemmas, and the command line that gives it.
    def test_the_tool_record_names_the_edition_and_the_command
      tools = Nabu::MCP::Tools.new(catalog: @catalog, fulltext: @fulltext, alignments: @registry)
      result = tools.call("nabu_keywords", { "of" => ["urn:nabu:plain:john"], "against_of" => ["urn:nabu:plain:mark"],
                                             "min" => 1 })
      body = JSON.parse(result[:content].fetch(0).fetch(:text))
      assert_equal ["keywords", "ok", "passage attestations"], body.values_at("type", "status", "unit")
      assert_equal ["πιστεύω", 6, 1], body.fetch("rows").first.values_at("lemma", "in_a", "in_b")
      assert_match(/G².*log ratio/, body.fetch("measures"))
      assert_equal({ "edition" => "tagged", "document" => "urn:nabu:tagged:john" },
                   body.dig("lemmas_from", "urn:nabu:plain:john"))
      assert_equal "nabu keywords --min 1 --of urn:nabu:plain:john --against-of urn:nabu:plain:mark",
                   body.fetch("command")
      assert_raises(Nabu::MCP::Tools::InvalidArguments) { tools.call("nabu_keywords", { "of" => ["urn:nabu:plain:john"] }) }
    end

    def test_without_a_registry_the_words_are_read
      result = keywords(alignments: nil).run(of: ["urn:nabu:plain:john"], against: ["urn:nabu:plain:mark"], min: 1)
      assert_equal :words, result.unit
      assert_empty result.lemmas_from
      assert_equal "πιστεύω", result.rows.first.lemma
    end
  end
end
