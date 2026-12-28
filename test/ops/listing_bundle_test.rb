# frozen_string_literal: true

require "test_helper"
require "digest"
require "json"
require "rbconfig"
require "tmpdir"
require "yaml"
require "nabu/ops/listing_bundle"

module Ops
  # The registry listing's one-file bundle (server.json's `mcpb` package).
  # The MCP Registry requires the bundle's sha256 beside its download URL,
  # and the file exists only once the release workflow has packed it, so
  # the committed server.json names the URL and the listing step fills the
  # hash from the release's own asset just before it publishes.
  class ListingBundleTest < Minitest::Test
    L = Nabu::Ops::ListingBundle
    ROOT = File.expand_path("../..", __dir__)

    def server(version: "2.0.0", mcpb: :default)
      packages = [{ "registryType" => "oci", "identifier" => "ghcr.io/arvicco/nabu-ancient-corpora:#{version}",
                    "transport" => { "type" => "stdio" } }]
      packages << (mcpb == :default ? L.package(version: version) : mcpb) if mcpb
      { "name" => "io.github.arvicco/nabu-ancient-corpora", "version" => version, "packages" => packages }
    end

    def with_bundle(name, bytes = "PK bundle bytes")
      Dir.mktmpdir do |dir|
        path = File.join(dir, name)
        File.binwrite(path, bytes)
        yield path
      end
    end

    def test_the_package_names_the_release_download_url
      package = L.package(version: "2.0.0")
      assert_equal "mcpb", package["registryType"]
      assert_equal "https://github.com/arvicco/nabu/releases/download/v2.0.0/nabu-ancient-corpora-2.0.0.mcpb",
                   package["identifier"]
      assert_includes package["identifier"], "mcp", "the registry refuses an mcpb URL without the string mcp"
      assert_equal({ "type" => "stdio" }, package["transport"])
      refute package.key?("fileSha256"), "the committed listing carries no hash; the listing step fills it"
    end

    def test_fill_writes_the_sha256_of_the_release_asset
      with_bundle("nabu-ancient-corpora-2.0.0.mcpb") do |path|
        filled = JSON.parse(L.fill(JSON.generate(server), bundle_path: path))
        mcpb = filled["packages"].find { |pkg| pkg["registryType"] == "mcpb" }
        assert_equal Digest::SHA256.file(path).hexdigest, mcpb["fileSha256"]
        assert_equal "oci", filled["packages"].first["registryType"], "the container package stays first, untouched"
      end
    end

    def test_fill_refuses_a_bundle_of_another_version
      with_bundle("nabu-ancient-corpora-1.9.0.mcpb") do |path|
        error = assert_raises(L::Refused) { L.fill(JSON.generate(server), bundle_path: path) }
        assert_match(/1\.9\.0/, error.message)
      end
    end

    def test_fill_refuses_an_identifier_off_the_version_line
      stale = L.package(version: "1.9.0")
      with_bundle("nabu-ancient-corpora-2.0.0.mcpb") do |path|
        error = assert_raises(L::Refused) { L.fill(JSON.generate(server(mcpb: stale)), bundle_path: path) }
        assert_match(/identifier/, error.message)
      end
    end

    def test_fill_refuses_a_missing_or_empty_file
      assert_raises(L::Refused) { L.fill(JSON.generate(server), bundle_path: "/nonexistent/x.mcpb") }
      with_bundle("nabu-ancient-corpora-2.0.0.mcpb", "") do |path|
        assert_raises(L::Refused) { L.fill(JSON.generate(server), bundle_path: path) }
      end
    end

    def test_fill_refuses_a_listing_that_offers_no_bundle
      with_bundle("nabu-ancient-corpora-2.0.0.mcpb") do |path|
        assert_raises(L::Refused) { L.fill(JSON.generate(server(mcpb: nil)), bundle_path: path) }
      end
    end

    def test_unfilled_names_a_bundle_package_without_its_hash
      assert L.unfilled?(server)
      refute L.unfilled?(server(mcpb: nil))
      refute L.unfilled?(server(mcpb: L.package(version: "2.0.0").merge("fileSha256" => "a" * 64)))
    end

    # -- the repository's own listing ---------------------------------------

    def repo_server
      JSON.parse(File.read(File.join(ROOT, "server.json")))
    end

    def test_the_repo_listing_offers_the_bundle_on_the_version_line
      mcpb = repo_server["packages"].find { |pkg| pkg["registryType"] == "mcpb" }
      refute_nil mcpb, "server.json offers the one-file bundle beside the container"
      assert_equal L.package(version: repo_server.fetch("version")), mcpb,
                   "the bundle URL moves with the version bump (ops §12 step 2); its hash is filled at listing"
      assert_equal "oci", repo_server["packages"].first["registryType"]
    end

    def test_the_release_workflow_fills_the_hash_before_it_publishes
      steps = YAML.safe_load_file(File.join(ROOT, ".github", "workflows", "demo-release.yml"))
                  .dig("jobs", "registry-publish", "steps")
      names = steps.map { |step| step["name"] }
      fill = steps.index { |step| step["run"].to_s.include?("script/listing-bundle") }
      publish = steps.index { |step| step["run"].to_s.include?("mcp-publisher publish") }
      refute_nil fill, "registry-publish fills the bundle's hash (#{names})"
      assert_operator fill, :<, publish
      assert_match(/gh release download/, steps[fill]["run"], "the hash is taken from the release's own asset")
    end

    def test_the_script_fills_server_json_in_place
      with_bundle("nabu-ancient-corpora-2.0.0.mcpb") do |path|
        json = File.join(File.dirname(path), "server.json")
        File.write(json, JSON.pretty_generate(server))
        out = IO.popen([RbConfig.ruby, File.join(ROOT, "script", "listing-bundle"), json, path], err: %i[child out],
                       &:read)
        assert_predicate Process.last_status, :success?, out
        assert_equal Digest::SHA256.file(path).hexdigest,
                     JSON.parse(File.read(json))["packages"].last["fileSha256"]
      end
    end
  end
end
