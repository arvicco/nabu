# frozen_string_literal: true

require "test_helper"
require "digest"

module Adapters
  # Nabu::Adapters::DbbeGold — the DBBE linguistic gold standard registered
  # as a FEATURE MODULE: discover yields nothing, parse unreachable; the
  # dbbe source lays its tokens (test/adapters/dbbe_test.rb, the gold-layer
  # cases; the join itself: test/adapters/dbbe_gold_layer_test.rb).
  class DbbeGoldTest < Minitest::Test
    FIXTURES = Nabu::TestSupport.fixtures("dbbe-gold")
    GOLD = File.join(FIXTURES, "lingAnn_GS_medievalGreek.tsv")
    ADAPTER = Nabu::Adapters::DbbeGold

    def registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))

    def test_registry_carries_a_wired_module_row_on_dbbe
      entry = registry["dbbe-gold"]
      refute_nil entry
      assert entry.feature_module?, "an annotation layer mints no documents: kind module"
      assert entry.wired, "wired after the verified first fetch"
      assert_equal "manual", entry.sync_policy
      assert_equal %w[dbbe], entry.requires
      assert_instance_of ADAPTER, entry.build_adapter
    end

    def test_manifest_records_both_licence_statements_and_credits_the_authors
      manifest = ADAPTER.manifest
      assert_equal "attribution", manifest.license_class, "README CC BY 4.0 beside the CC0 LICENSE: the stricter"
      assert_includes File.read(File.join(FIXTURES, "LICENSE")), "CC0 1.0 Universal"
      assert_includes File.read(File.join(FIXTURES, "README.upstream.md")),
                      "Unless stated otherwise, the datasets are released under the [CC BY 4.0 License]"
      assert_match(/Swaelens/, manifest.credit)
      assert_match(/10\.1007/, manifest.credit)
    end

    def test_discover_yields_no_documents_and_parse_is_unreachable
      adapter = ADAPTER.new
      assert_empty adapter.discover(FIXTURES).to_a
      ref = Nabu::DocumentRef.new(source_id: "dbbe-gold", id: "urn:nabu:dbbe-gold:x", path: FIXTURES, metadata: {})
      assert_match(/annotation layer/, assert_raises(Nabu::ParseError) { adapter.parse(ref) }.message)
    end

    def test_the_file_is_read_beside_a_dbbe_workdir
      assert_equal File.expand_path("/c/dbbe-gold/lingAnn_GS_medievalGreek.tsv"), ADAPTER.path_beside("/c/dbbe")
    end

    def test_fetch_lands_the_pinned_file_at_the_commit
      body = File.binread(GOLD)
      stub_request(:get, ADAPTER::URL).to_return(status: 200, body: body)
      assert_includes ADAPTER::URL, ADAPTER::COMMIT
      Dir.mktmpdir do |workdir|
        report = ADAPTER.new(sha256: Digest::SHA256.hexdigest(body)).fetch(workdir)
        assert_equal Digest::SHA256.hexdigest(body), report.sha
        assert_equal body, File.binread(File.join(workdir, ADAPTER::FILENAME))
      end
    end

    def test_fetch_aborts_on_a_pin_mismatch_before_writing
      stub_request(:get, ADAPTER::URL).to_return(status: 200, body: "not the gold standard")
      Dir.mktmpdir do |workdir|
        error = assert_raises(Nabu::FetchError) { ADAPTER.new.fetch(workdir) }
        assert_match(/drifted/, error.message)
        refute File.exist?(File.join(workdir, ADAPTER::FILENAME))
      end
    end
  end
end
