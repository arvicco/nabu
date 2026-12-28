# frozen_string_literal: true

require "test_helper"

module Ops
  # Nabu::Ops::PassageLengthCensus: the printed half of
  # `rake "passages:lengths[threshold]"` — per source, then the longest by urn.
  class PassageLengthCensusTest < Minitest::Test
    include StoreTestDB

    def setup
      @catalog = store_test_db
      source = Nabu::Store::Source.create(slug: "chron", name: "Chronicles", adapter_class: "X",
                                          license_class: "open")
      doc = Nabu::Store::Document.create(source_id: source.id, urn: "urn:nabu:chron:a", title: "t",
                                         language: "grc", content_sha256: "x", revision: 1)
      [12_345, 1_500, 30].each_with_index do |length, index|
        Nabu::Store::Passage.create(document_id: doc.id, urn: "urn:nabu:chron:a:#{index + 1}", sequence: index,
                                    language: "grc", text: "x" * length, text_normalized: "x",
                                    content_sha_raw: "x", revision: 1)
      end
    end

    def test_the_report_counts_per_source_and_names_the_longest
      report = Nabu::Ops::PassageLengthCensus.new(catalog: @catalog, threshold: 1_000).report

      assert_equal <<~TEXT.chomp, report
        passages:lengths — 2 live passages of 1,000 characters or more, in 1 source
          per source (passages · longest):
            chron  2  12,345
          the longest 2:
            12,345  urn:nabu:chron:a:1  (chron)
             1,500  urn:nabu:chron:a:2  (chron)
      TEXT
    end

    def test_nothing_that_long_is_one_line
      report = Nabu::Ops::PassageLengthCensus.new(catalog: @catalog, threshold: 20_000).report

      assert_equal "passages:lengths — no live passage of 20,000 characters or more", report
    end
  end
end
