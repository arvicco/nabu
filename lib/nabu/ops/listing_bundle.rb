# frozen_string_literal: true

require "digest"
require "json"
require_relative "../errors"

module Nabu
  module Ops
    # The one-file bundle on the MCP Registry listing (server.json's `mcpb`
    # package, beside the container). The registry requires the bundle's
    # download URL AND its sha256 (`fileSha256`; clients check it before
    # installing), and the `.mcpb` exists only once the release workflow
    # has packed it and attached it to the GitHub release. So the committed
    # server.json names the URL on the one version line (it moves with the
    # step-2 bump, like the container tag) and carries no hash; the
    # listing step (`registry-publish`, fired by hand after the release
    # runbook's test install — docs/ops.md §12) downloads the release's own
    # asset and fills the hash just before it publishes:
    #
    #   script/listing-bundle server.json nabu-ancient-corpora-X.Y.Z.mcpb
    #
    # Stdlib only, so the workflow runs it on a bare runner Ruby.
    module ListingBundle
      REPOSITORY = "arvicco/nabu"
      FILE_STEM = "nabu-ancient-corpora"
      REGISTRY_TYPE = "mcpb"

      # A precondition failed; nothing was written.
      class Refused < Nabu::Error; end

      def self.file_name(version) = "#{FILE_STEM}-#{version}.mcpb"

      def self.identifier(version)
        "https://github.com/#{REPOSITORY}/releases/download/v#{version}/#{file_name(version)}"
      end

      # The package as committed in server.json (no hash).
      def self.package(version:)
        { "registryType" => REGISTRY_TYPE, "identifier" => identifier(version), "transport" => { "type" => "stdio" } }
      end

      def self.bundle_package(server) = Array(server["packages"]).find { |pkg| pkg["registryType"] == REGISTRY_TYPE }

      # True when the listing offers the bundle but its hash is not filled
      # yet — publishing such a server.json would be refused by the registry.
      def self.unfilled?(server)
        package = bundle_package(server)
        !package.nil? && !package["fileSha256"].to_s.match?(/\A[0-9a-f]{64}\z/)
      end

      # server.json text in, server.json text out with the bundle's hash.
      def self.fill(server_json, bundle_path:)
        server = JSON.parse(server_json)
        version = server.fetch("version")
        package = bundle_package(server) or raise Refused, "server.json offers no #{REGISTRY_TYPE} package"
        unless package["identifier"] == identifier(version)
          raise Refused, "server.json #{version}: the bundle identifier is #{package['identifier'].inspect}, " \
                         "expected #{identifier(version)} (bump it with the version)"
        end
        unless File.basename(bundle_path) == file_name(version)
          raise Refused, "#{File.basename(bundle_path)} is not this release's bundle (#{file_name(version)})"
        end
        unless File.file?(bundle_path) && File.size(bundle_path).positive?
          raise Refused, "#{bundle_path}: missing or empty"
        end

        package["fileSha256"] = Digest::SHA256.file(bundle_path).hexdigest
        "#{JSON.pretty_generate(server)}\n"
      end
    end
  end
end
