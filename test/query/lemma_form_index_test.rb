# frozen_string_literal: true

require "test_helper"
require "json"
require "tmpdir"

module Query
  # Nabu::Query::LemmaFormIndex: the form-keyed index on the lemma
  # surface-form table (spelling → lemmas), ensured at the rebuild close
  # and by `rake index:lemma_form_index`, kept by SQLite through the
  # incremental path, read in one range per spelling.
  class LemmaFormIndexTest < Minitest::Test
    include StoreTestDB

    Index = Nabu::Query::LemmaFormIndex

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      @source = Nabu::Store::Source.create(slug: "proiel", name: "PROIEL", adapter_class: "TestAdapter",
                                           license_class: "open")
    end

    def teardown
      @fulltext.disconnect
    end

    # The real λέγω attestations of the UD grc PROIEL fixture (εἶπας,
    # λέγειν, εἰπεῖν) beside σύ.
    def seed
      doc = Nabu::Store::Document.create(source_id: @source.id, urn: "urn:d", title: "T", language: "grc",
                                         content_sha256: "x", revision: 1, withdrawn: false)
      passage(doc, "urn:d:1", 0, [%w[σύ σὺ], %w[λέγω εἶπας]])
      passage(doc, "urn:d:2", 1, [%w[λέγω λέγειν], %w[λέγω εἰπεῖν]])
      passage(doc, "urn:d:3", 2, [%w[λέγω λέγει]])
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
    end

    def passage(document, urn, sequence, pairs)
      text = pairs.map(&:last).join(" ")
      Nabu::Store::Passage.create(
        document_id: document.id, urn: urn, sequence: sequence, language: "grc", text: text, text_normalized: text,
        annotations_json: JSON.generate({ "tokens" => pairs.map { |l, f| { "lemma" => l, "form" => f } } }),
        content_sha_raw: "x#{urn}", revision: 1, withdrawn: false
      )
    end

    def test_ensure_builds_the_index_once_and_lemmas_of_reads_it
      seed
      refute Index.present?(@fulltext), "the wholesale derivation itself does not build it"
      assert_equal :built, Index.ensure!(@fulltext)
      assert Index.present?(@fulltext)
      assert_equal :present, Index.ensure!(@fulltext), "idempotent"

      assert_equal [["λεγω", 1]], Index.lemmas_of(@fulltext, ["λεγει"])
      assert_equal [["λεγω", 1], ["συ", 1]], Index.lemmas_of(@fulltext, %w[ειπειν συ]).sort
      assert_empty Index.lemmas_of(@fulltext, ["ουδεν"])
    end

    def test_the_index_is_kept_through_the_incremental_path
      seed
      Index.ensure!(@fulltext)
      Nabu::Store::Passage.first(urn: "urn:d:3").update(
        text: "λέγει λέγουσι", text_normalized: "λέγει λέγουσι",
        annotations_json: JSON.generate({ "tokens" => [{ "lemma" => "λέγω", "form" => "λέγει" },
                                                       { "lemma" => "λέγω", "form" => "λέγουσι" }] })
      )
      Nabu::Store::Indexer.refresh_source!(catalog: @catalog, fulltext: @fulltext, slug: "proiel")

      assert Index.present?(@fulltext)
      assert_equal [["λεγω", 1]], Index.lemmas_of(@fulltext, ["λεγουσι"])
    end

    def test_no_table_is_reported_never_created
      assert_equal :no_table, Index.ensure!(@fulltext)
      refute @fulltext.table_exists?(Nabu::Store::LemmaForms::TABLE)
    end

    # The rebuild close ensures it on the instance's fulltext file.
    def test_the_rebuild_close_ensures_the_index
      Dir.mktmpdir("nabu-form-index") do |root|
        config = Nabu::Config.new(canonical_dir: File.join(root, "canonical"), db_dir: root,
                                  sources_path: File.join(root, "sources.yml"),
                                  config_path: File.join(root, "nabu.yml"))
        fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
        seed_into(fulltext)
        fulltext.disconnect

        assert_equal :built, Nabu::Ops::RebuildEntry.lemma_form_index!(config: config)
        fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
        assert Index.present?(fulltext)
        fulltext.disconnect
      end
    end

    def test_the_rebuild_close_without_a_fulltext_file_does_nothing
      Dir.mktmpdir("nabu-form-index") do |root|
        config = Nabu::Config.new(canonical_dir: File.join(root, "canonical"), db_dir: root,
                                  sources_path: File.join(root, "sources.yml"),
                                  config_path: File.join(root, "nabu.yml"))
        assert_equal :no_table, Nabu::Ops::RebuildEntry.lemma_form_index!(config: config)
        refute File.exist?(config.fulltext_path)
      end
    end

    private

    def seed_into(fulltext)
      original = @fulltext
      @fulltext = fulltext
      seed
    ensure
      @fulltext = original
    end
  end
end
