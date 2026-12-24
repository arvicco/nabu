# frozen_string_literal: true

require "test_helper"

module Query
  # Nabu::Query::LicenseMix: where one effective licence class lives,
  # source by source, off the source_stats derived table.
  class LicenseMixTest < Minitest::Test
    include StoreTestDB

    def setup
      @catalog = store_test_db
      @open = source("open-src", "open")
      @mixed = source("mixed-src", "open")
      @closed = source("closed-src", "nc")
    end

    def source(slug, klass)
      Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: "T", license_class: klass)
    end

    def doc(source, urn, languages, license: nil)
      document = Nabu::Store::Document.create(source_id: source.id, urn: urn, title: urn, language: languages.first,
                                              content_sha256: urn, revision: 1, withdrawn: false,
                                              license_override: license)
      languages.each_with_index do |language, index|
        Nabu::Store::Passage.create(document_id: document.id, urn: "#{urn}:#{index}", sequence: index,
                                    language: language, text: "x", text_normalized: "x",
                                    content_sha_raw: "#{urn}#{index}", revision: 1, withdrawn: false)
      end
    end

    def split(klass, **)
      Nabu::Store::SourceStats.derive!(@catalog, note: "test")
      Nabu::Query::LicenseMix.new(catalog: @catalog).split(klass, **)
    end

    def seed
      doc(@open, "urn:o", %w[lat lat])
      doc(@mixed, "urn:m1", %w[lat])
      doc(@mixed, "urn:m2", %w[grc], license: "restricted")
      doc(@closed, "urn:c", %w[lat])
    end

    def test_the_sources_split_pure_mixed_and_zero_for_a_class
      seed
      result = split("open")
      assert_equal %w[open-src], result.pure
      assert_equal %w[mixed-src], result.mixed
      assert_equal %w[closed-src], result.zero
      result = split("restricted")
      assert_equal [], result.pure
      assert_equal %w[mixed-src], result.mixed, "an override to the class reaches a source of another class"
      assert_equal %w[closed-src open-src], result.zero.sort
    end

    def test_a_language_reads_the_passages_in_that_language_only
      seed
      result = split("open", lang: "lat")
      assert_equal %w[mixed-src open-src], result.pure.sort, "the restricted passage is Greek: Latin is all open"
      assert_empty result.mixed
      result = split("restricted", lang: "grc")
      assert_equal %w[mixed-src], result.pure
      assert_empty result.zero, "a source with no Greek passage is in no list"
    end

    def test_the_scope_limits_the_sources
      seed
      assert_equal %w[open-src], split("open", sources: %w[open-src closed-src]).pure
      assert_equal %w[closed-src], split("open", sources: %w[open-src closed-src]).zero
    end

    def test_stats_not_derived_for_a_source_holding_documents_is_not_known
      seed
      assert split("open"), "derived: known"
      doc(source("late-src", "open"), "urn:l", %w[lat])
      assert_nil Nabu::Query::LicenseMix.new(catalog: @catalog).split("open"), "a source the stats never counted"
      source("empty-src", "open")
      assert split("open"), "a source with no documents needs no row"
    end

    def test_an_override_to_the_sources_own_class_stays_of_it
      doc(@closed, "urn:c", %w[lat], license: "nc")
      assert_equal %w[closed-src], split("nc").pure
    end
  end
end
