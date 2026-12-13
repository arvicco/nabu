# frozen_string_literal: true

require "test_helper"

module Adapters
  # Nabu::Adapters::Ligre — the LiGre Lemma Bank registered as a FEATURE
  # MODULE (kind: module), the Greek twin of the LiLa module: discover
  # yields NOTHING and parse is unreachable. Its data is the pure read seam
  # Nabu::Ligre (test/ligre_test.rb); this file pins the module-row /
  # manifest contract.
  class LigreTest < Minitest::Test
    FIXTURES = Nabu::TestSupport.fixtures("ligre")

    def test_registry_carries_the_module_row_wired_and_manual
      entry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))["ligre"]
      refute_nil entry, "ligre must be registered in config/sources/"
      assert entry.feature_module?, "a lemma-spine instrument is a kind: module row"
      assert entry.wired, "wired after the verified first fetch of 2026-12-13"
      assert_equal "manual", entry.sync_policy
      assert_includes entry.axes, "classical"
    end

    def test_manifest_is_by_sa_attribution_verbatim
      manifest = Nabu::Adapters::Ligre.manifest
      assert_equal "ligre", manifest.id
      assert_equal "attribution", manifest.license_class
      assert_includes manifest.license, "CC BY-SA 4.0"
      assert_includes manifest.license, "Attribution-ShareAlike 4.0 International"
      assert_equal "ligre-turtle", manifest.parser_family
    end

    def test_discover_yields_no_documents_and_parse_is_unreachable
      adapter = Nabu::Adapters::Ligre.new
      assert_empty adapter.discover(FIXTURES).to_a
      ref = Nabu::DocumentRef.new(source_id: "ligre", id: "urn:nabu:ligre:x", path: FIXTURES, metadata: {})
      error = assert_raises(Nabu::ParseError) { adapter.parse(ref) }
      assert_match(/lemma-spine instrument/, error.message)
    end

    def test_fetch_pins_the_release_tag_and_the_sparse_cone
      assert_equal "v0.8.1", Nabu::Adapters::Ligre::RELEASE_TAG
      assert_equal ["ttl/ligre_lemmabank.ttl", "README.md", "LICENSE", "LICENSE-DATA.md"],
                   Nabu::Adapters::Ligre::SPARSE_PATHS
    end
  end
end
