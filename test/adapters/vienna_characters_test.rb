# frozen_string_literal: true

require "test_helper"
require "tmpdir"

module Adapters
  # Nabu::Adapters::TirCharacters / LexlepCharacters — the Character pages
  # of the Raetic and Lepontic wikis registered as sign-list MODULES
  # (kind: module): discover yields nothing and parse is unreachable; the
  # data rides Nabu::SignLists::WikiCharacters (test/sign_lists/). Here: the
  # module rows, the manifests' licence, and the fetch (WebMock) taking the
  # Character category only.
  class ViennaCharactersTest < Minitest::Test
    CLASSES = {
      "tir-characters" => [Nabu::Adapters::TirCharacters, "https://tir.univie.ac.at/api.php"],
      "lexlep-characters" => [Nabu::Adapters::LexlepCharacters, "https://lexlep.univie.ac.at/api.php"]
    }.freeze

    def registry
      Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    end

    def test_registry_carries_the_module_rows_wired_and_manual_in_the_signs_group
      CLASSES.each do |slug, (klass, _)|
        entry = registry[slug]
        refute_nil entry, "#{slug} must be registered"
        assert entry.feature_module?, "a sign list is a kind: module row"
        assert entry.wired, "wired after the verified first sync of 2026-12-28"
        assert_equal "manual", entry.sync_policy
        assert_equal klass, entry.adapter_class
        assert_includes registry.group_members("signs"), slug
      end
    end

    def test_manifests_carry_the_wiki_licence_and_class_nc
      assert_equal Nabu::Adapters::Tir.manifest.license, Nabu::Adapters::TirCharacters.manifest.license
      assert_equal Nabu::Adapters::Lexlep.manifest.license, Nabu::Adapters::LexlepCharacters.manifest.license
      CLASSES.each_key do |slug|
        klass = CLASSES.fetch(slug).first
        assert_equal slug, klass.manifest.id
        assert_equal "nc", klass.manifest.license_class
      end
    end

    def test_discover_yields_no_documents_and_parse_is_unreachable
      CLASSES.each do |slug, (klass, _)|
        adapter = klass.new(delay: 0)
        assert_empty adapter.discover(Nabu::TestSupport.fixtures(slug)).to_a
        ref = Nabu::DocumentRef.new(source_id: slug, id: "urn:nabu:#{slug}:x", path: ".", metadata: {})
        assert_match(/sign-list instrument/, assert_raises(Nabu::ParseError) { adapter.parse(ref) }.message)
      end
    end

    def test_fetch_crawls_the_character_category_only
      CLASSES.each_value do |klass, api|
        stub_request(:get, api)
          .with(query: hash_including("generator" => "categorymembers"))
          .to_return(status: 200, body: JSON.generate(
            { "query" => { "pages" => { "1" => { "pageid" => 1, "ns" => 0, "title" => "A", "lastrevid" => 7 } } } }
          ))
        stub_request(:get, api)
          .with(query: hash_including("prop" => "revisions"))
          .to_return(status: 200, body: JSON.generate(
            { "query" => { "pages" => { "1" => {
              "pageid" => 1, "ns" => 0, "title" => "A",
              "revisions" => [{ "revid" => 7, "timestamp" => "2026-12-28T00:00:00Z",
                                "slots" => { "main" => { "*" => "{{character\n|name=alpha\n}}" } } }]
            } } } }
          ))
        Dir.mktmpdir do |dir|
          klass.new(delay: 0).fetch(dir)
          assert File.file?(File.join(dir, "pages", "Character", "A.json"))
          assert_requested :get, api, query: hash_including("gcmtitle" => "Category:Character"), times: 1
          assert_not_requested :get, api, query: hash_including("gcmtitle" => "Category:Inscription")
        end
      end
    end
  end
end
