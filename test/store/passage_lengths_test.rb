# frozen_string_literal: true

require "test_helper"

module Store
  # Store::PassageLengths: the census of passages of extreme length (one
  # chronicle filed as a single passage of a million characters), read-only,
  # and the per-passage check the loader's guard reports through.
  class PassageLengthsTest < Minitest::Test
    include StoreTestDB

    def setup
      @catalog = store_test_db
    end

    def source(slug)
      Nabu::Store::Source.create(slug: slug, name: slug.upcase, adapter_class: "X", license_class: "open")
    end

    def add(source, urn, texts, withdrawn: false)
      doc = Nabu::Store::Document.create(source_id: source.id, urn: urn, title: "t", language: "grc",
                                         content_sha256: "x", revision: 1, withdrawn: withdrawn)
      texts.each_with_index do |text, index|
        Nabu::Store::Passage.create(document_id: doc.id, urn: "#{urn}:#{index + 1}", sequence: index,
                                    language: "grc", text: text, text_normalized: text,
                                    content_sha_raw: "x", revision: 1)
      end
    end

    # Characters, not bytes: a Greek passage of 60 characters is 120 bytes
    # and stays under a threshold of 100 characters.
    def test_the_census_counts_characters_per_source_and_lists_the_longest
      greek = source("greekish")
      latin = source("latinish")
      add(greek, "urn:nabu:greekish:a", ["λόγος " * 30, "ἀρχή" * 10, "α" * 250])
      add(latin, "urn:nabu:latinish:b", ["x" * 120, "y" * 101, "short"])
      add(latin, "urn:nabu:latinish:gone", ["z" * 900], withdrawn: true)

      census = Nabu::Store::PassageLengths.census(@catalog, threshold: 101, top: 3)

      assert_equal 101, census.threshold
      assert_equal([["greekish", 2, 250], ["latinish", 2, 120]],
                   census.per_source.map { |count| [count.source, count.passages, count.longest] })
      assert_equal([["urn:nabu:greekish:a:3", "greekish", 250], ["urn:nabu:greekish:a:1", "greekish", 180],
                    ["urn:nabu:latinish:b:1", "latinish", 120]],
                   census.longest.map { |long| [long.urn, long.source, long.characters] })
      assert_equal 4, census.total
    end

    def test_a_library_with_nothing_that_long_says_so
      add(source("tiny"), "urn:nabu:tiny:a", ["short"])
      census = Nabu::Store::PassageLengths.census(@catalog)

      assert_equal Nabu::Store::PassageLengths::THRESHOLD, census.threshold
      assert_equal 0, census.total
      assert_empty census.per_source
      assert_empty census.longest
    end

    def test_the_guard_names_a_passage_over_the_threshold_and_nothing_else
      long = Nabu::Passage.new(urn: "urn:nabu:x:1", language: "grc", text: "α" * 12, sequence: 0)
      short = Nabu::Passage.new(urn: "urn:nabu:x:2", language: "grc", text: "α" * 11, sequence: 1)

      assert_equal 12, Nabu::Store::PassageLengths.oversized(long, threshold: 12)
      assert_nil Nabu::Store::PassageLengths.oversized(short, threshold: 12)
      assert_nil Nabu::Store::PassageLengths.oversized(long)
    end
  end
end
