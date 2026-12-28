# frozen_string_literal: true

require "test_helper"

module Store
  # The loader's length guard: a passage of Store::PassageLengths::THRESHOLD
  # characters or more is named in the run's findings and stored whole —
  # the guard reports, it never truncates canonical text.
  class LoaderOversizedTest < Minitest::Test
    include StoreTestDB

    def setup
      @db = store_test_db
      @source = Nabu::Store::Source.create(slug: "test_adapter", name: "Test", adapter_class: "TestAdapter",
                                           license_class: "open")
      @loader = Nabu::Store::Loader.new(db: @db, source: @source)
    end

    def document(texts)
      doc = Nabu::Document.new(urn: "urn:nabu:test:long", language: "grc", title: "Long",
                               canonical_path: "/canonical/test/long.txt")
      texts.each_with_index do |text, index|
        doc << Nabu::Passage.new(urn: "urn:nabu:test:long:#{index + 1}", language: "grc", text: text,
                                 sequence: index)
      end
      doc
    end

    def test_a_passage_at_the_threshold_is_reported_and_stored_whole
      threshold = Nabu::Store::PassageLengths::THRESHOLD
      long = "λ" * threshold
      report = @loader.load([document(["μῆνιν ἄειδε", long, "λ" * (threshold - 1)])])

      oversized = report.findings.of("oversized")
      assert_equal ["urn:nabu:test:long:2"], oversized.map(&:subject)
      assert_includes oversized.first.detail, "#{threshold} characters"
      assert_equal long, Nabu::Store::Passage.first(urn: "urn:nabu:test:long:2").text, "never cut"
      assert_equal 1, report.added
    end

    def test_a_notice_does_not_count_as_a_failing_finding
      assert_includes Nabu::Store::RunFindings::NOTICES, "oversized"
      assert_includes Nabu::Store::RunFindings::KINDS, "oversized"
    end
  end
end
