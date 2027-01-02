# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

module Adapters
  # Nabu::Adapters::Hetkonk — Košak's Konkordanz der hethitischen
  # Keilschrifttafeln as a feature module: discover mints nothing; fetch
  # POSTs the query form once per CTH span into span-NN.html, all-or-
  # nothing, each answer checked against its own count line, paced and
  # breaker-guarded. The record reader, bands and sites are tested with the
  # lane (test/store/timeline_builder/hetkonk_dates_test.rb). No network:
  # WebMock stubs.
  class HetkonkTest < Minitest::Test
    FIXTURES = Nabu::TestSupport.fixtures("hetkonk")
    ADAPTER = Nabu::Adapters::Hetkonk
    RECORDS = Nabu::Store::TimelineBuilder::HetkonkRecords
    PAGE = File.read(File.join(FIXTURES, "span-07.html"), encoding: "UTF-8")

    # The fixture page with its count line made to state its trimmed rows
    # (12 leads, 31 rows) — a complete answer in upstream's exact shape.
    COMPLETE = PAGE.sub("(Oben 687 Tafeln, 792 Fragmente)", "(Oben 12 Tafeln, 31 Fragmente)")
    EMPTY = PAGE.sub(%r{<tr><td id='y1'>.*</TABLE>}m, "</TABLE>")
                .sub("(Oben 687 Tafeln, 792 Fragmente)", "(Oben 0 Tafeln, 0 Fragmente)")

    def adapter = ADAPTER.new(delay: 0)

    def stub_spans(body_for = ->(_span) { EMPTY })
      ADAPTER::SPANS.each do |span|
        stub_request(:post, ADAPTER::QUERY_URL)
          .with(body: hash_including("xcthspan" => span.to_s))
          .to_return(status: 200, body: body_for.call(span))
      end
    end

    # --- registry / module shape ----------------------------------------------

    def test_registry_carries_the_module_row_manual_and_wired
      registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
      entry = registry["hetkonk"]
      refute_nil entry, "hetkonk must be registered in config/sources/"
      assert entry.feature_module?
      assert_equal "manual", entry.sync_policy
      assert entry.wired, "wired since its first sync of 2027-01-02"
    end

    def test_manifest_records_the_licence_verbatim
      manifest = ADAPTER.manifest
      assert_equal "hetkonk", manifest.id
      assert_equal "attribution", manifest.license_class
      assert_includes manifest.license, "Creative Commons Attribution-ShareAlike 4.0 International License"
      assert_includes manifest.license, "hethiter.net/: hetkonk (2.plus)"
    end

    def test_discover_yields_no_documents_and_parse_is_unreachable
      adapter = ADAPTER.new
      assert_empty adapter.discover(FIXTURES).to_a
      ref = Nabu::DocumentRef.new(source_id: "hetkonk", id: "urn:nabu:hetkonk:x", path: FIXTURES, metadata: {})
      assert_raises(Nabu::ParseError) { adapter.parse(ref) }
    end

    def test_the_fetch_is_declared_and_the_start_page_answers_liveness
      assert_equal({ requests: 13, delay: 2.0 }, ADAPTER.fetch_declaration)
      target = ADAPTER.http_probe_targets.fetch(0)
      assert_equal "https://hethport.net/hetkonk/", target.zip_url
      assert target.liveness_only
    end

    def test_the_form_body_is_the_forms_own_fields_with_only_the_span_set
      body = URI.decode_www_form(ADAPTER.form_body(7)).to_h
      assert_equal "7", body.fetch("xcthspan")
      assert_equal "0", body.fetch("xsortix")
      assert_equal 17, body.size
      assert(body.except("xcthspan", "xsortix").values.all?(&:empty?))
    end

    # --- fetch -----------------------------------------------------------------

    def test_fetch_writes_every_span_verbatim_and_counts_them
      stub_spans(->(span) { span == 7 ? COMPLETE : EMPTY })
      Dir.mktmpdir do |dir|
        report = adapter.fetch(dir)
        assert_equal (0..12).map { |span| format("span-%02d.html", span) }, Dir.children(dir).sort
        assert_equal COMPLETE, File.read(File.join(dir, "span-07.html"), encoding: "UTF-8")
        assert_includes report.notes, "12 tablets, 31 fragments in 13 CTH spans (13 requests)"
        assert_equal "Ḫattuša", RECORDS.site(RECORDS.index(dir).fetch("kub.25.23"))
      end
    end

    def test_an_answer_that_disagrees_with_its_own_count_refuses_the_whole_fetch
      stub_spans(->(span) { span == 7 ? PAGE : EMPTY }) # 12 leads against "687 Tafeln"
      Dir.mktmpdir do |dir|
        error = assert_raises(Nabu::FetchError) { adapter.fetch(dir) }
        assert_includes error.message, "span 7"
        assert_empty Dir.children(dir), "nothing written before every span checks"
      end
    end

    def test_a_server_error_refuses_the_fetch
      stub_spans
      stub_request(:post, ADAPTER::QUERY_URL).with(body: hash_including("xcthspan" => "3")).to_return(status: 503)
      Dir.mktmpdir do |dir|
        assert_raises(Nabu::FetchError) { adapter.fetch(dir) }
        assert_empty Dir.children(dir)
      end
    end

    def test_a_catalogue_that_would_lose_most_of_its_rows_trips_the_breaker
      Dir.mktmpdir do |dir|
        File.write(File.join(dir, "span-07.html"), COMPLETE)
        stub_spans
        assert_raises(Nabu::SyncAborted) { adapter.fetch(dir) }
        assert_equal COMPLETE, File.read(File.join(dir, "span-07.html"), encoding: "UTF-8")
        adapter.fetch(dir, force: true)
        assert_equal EMPTY, File.read(File.join(dir, "span-07.html"), encoding: "UTF-8")
      end
    end

    def test_requests_are_paced
      stub_spans
      waits = []
      Dir.mktmpdir do |dir|
        ADAPTER.new(delay: 2.0, sleeper: ->(seconds) { waits << seconds }).fetch(dir)
      end
      assert_equal [2.0] * 12, waits, "no wait before the first request"
    end
  end
end
