# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "support/adapter_conformance"

module Adapters
  # pracalit-htr-gt — O'Neill's Pracalit HTR ground truth (Zenodo 6967421,
  # CC BY 4.0): the Berlin Vetālapañcaviṃśati (Hs. Or. 6414, Newar, 1675)
  # in Unicode Newa, one passage per page image. Fixture: a verbatim-member
  # trim of the record's zip — Vetāla pages 0010–0011, and one specimen of
  # every rejected kind (a Hitopadeśa page, a page image, metadata.xml,
  # log.txt, .DS_Store, a __MACOSX resource fork, a directory entry).
  class PracalitHtrGtTest < Minitest::Test
    include AdapterConformance

    FIXTURES = Nabu::TestSupport.fixtures("pracalit-htr-gt")
    URN = "urn:nabu:pracalit-htr-gt:berlin-hs-or-6414"
    ADAPTER = Nabu::Adapters::PracalitHtrGt

    def conformance_adapter = ADAPTER.new
    def conformance_workdir = FIXTURES
    def conformance_expected_source_id = "pracalit-htr-gt"
    def conformance_search_source(passage) = ADAPTER.search_source(passage.text)

    def document
      @document ||= conformance_adapter.parse(conformance_adapter.discover(FIXTURES).first)
    end

    def test_discovers_the_vetala_as_one_document
      assert_equal [URN], conformance_adapter.discover(FIXTURES).map(&:id)
    end

    def test_every_rejected_member_is_skipped_by_rule
      skips = conformance_adapter.discovery_skips(FIXTURES)
      assert_equal 6, skips.skipped_by_rule, "1 Hitopadeśa page + 1 image + metadata.xml + 3 furniture"
      assert_equal 0, skips.unrecognized
      assert(skips.notes.any? { |note| note.include?("1 × Hitopadeśa, Berlin MIK I 4851") })
    end

    def test_a_workdir_without_the_zip_discovers_nothing
      Dir.mktmpdir { |dir| assert_empty conformance_adapter.discover(dir).to_a }
    end

    def test_one_passage_per_page_image_in_newa_script
      assert_equal %W[#{URN}:p0010 #{URN}:p0011], document.map(&:urn)
      first = document.first
      assert_equal "nwx", first.language
      assert first.text.start_with?("𑐖𑐷𑐰,𑐥𑑂𑐬𑐫𑑀𑐖𑐣𑐩𑐡𑐫𑐎𑑄,"), "the first line as keyed"
      assert_equal 6, first.text.lines.size
      refute_match(/ \n| \z/, first.text, "trailing blanks trimmed")
      assert_equal({ "lines" => 6, "image" => "MS B Vetala 6414-0010.jpg", "script" => "Newa" }, first.annotations)
    end

    def test_search_form_joins_lines_without_a_space
      assert_equal "ab", ADAPTER.search_source("a\nb")
    end

    def test_metadata_carries_date_place_and_shelfmark
      meta = document.metadata
      assert_equal 1675, meta.dig("date", "not_before")
      assert_includes meta.dig("date", "raw"), "NS 795/796"
      assert_equal "Nepal", meta["orig_place"]
      assert_equal "Hs. Or. 6414", meta["shelfmark"]
      assert_equal "tale collection", meta["genre"]
    end

    def test_a_zip_missing_the_record_md5_is_refused
      fetch = Struct.new(:md5) { def not_modified? = false }.new("0" * 32)
      error = assert_raises(Nabu::FetchError) { ADAPTER.new.send(:verify_pin!, fetch) }
      assert_includes error.message, ADAPTER::ZIP_MD5
    end
  end
end
