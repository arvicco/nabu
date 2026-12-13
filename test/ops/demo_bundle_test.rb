# frozen_string_literal: true

require "test_helper"
require "json"
require "uri"
require "yaml"
require "nabu/version"
require "nabu/mcp/tools"
require "nabu/ops/demo_publish"

module Ops
  # The demo as an MCP Bundle (`mcpb/`): a one-file `.mcpb` a desktop app
  # installs on open. It carries no server code — it starts the same
  # published container image as every other demo surface, so the reader
  # needs Docker. The manifest is checked offline against the format's
  # vendored JSON Schema (test/fixtures/mcpb/README.md says where it came
  # from), and its version and image tag ride the one release version line.
  class DemoBundleTest < Minitest::Test
    ROOT = File.expand_path("../..", __dir__)
    BUNDLE = File.join(ROOT, "mcpb")
    SCHEMA_PATH = File.join(ROOT, "test", "fixtures", "mcpb", "mcpb-manifest-v0.3.schema.json")
    P = Nabu::Ops::DemoPublish

    def manifest
      @manifest ||= JSON.parse(File.read(File.join(BUNDLE, "manifest.json")))
    end

    def schema
      @schema ||= JSON.parse(File.read(SCHEMA_PATH))
    end

    def image
      "#{P::IMAGE}:#{Nabu::VERSION}"
    end

    # -- a small draft-07 validator, enough for the vendored schema ----------
    #
    # Only the keywords the schema actually uses are implemented; the
    # keyword test below fails if a re-vendored schema brings a new one, so
    # an unimplemented keyword can never pass silently.

    KEYWORDS = %w[type properties required additionalProperties const enum items pattern
                  minLength $ref anyOf format].freeze
    ANNOTATIONS = %w[$schema description].freeze

    def schema_errors(value, node, path = "$")
      node = resolve(node.fetch("$ref")) if node.key?("$ref")
      errors = []
      errors << "#{path}: expected #{node['type']}" if node.key?("type") && !type_ok?(value, node["type"])
      return errors unless errors.empty?

      errors << "#{path}: must be #{node['const'].inspect}" if node.key?("const") && value != node["const"]
      errors << "#{path}: not one of #{node['enum']}" if node.key?("enum") && !node["enum"].include?(value)
      if value.is_a?(String)
        if node.key?("pattern") && !value.match?(Regexp.new(node["pattern"]))
          errors << "#{path}: does not match #{node['pattern']}"
        end
        errors << "#{path}: too short" if node.key?("minLength") && value.length < node["minLength"]
        errors << "#{path}: not a #{node['format']}" if node.key?("format") && !format_ok?(value, node["format"])
      end
      errors.concat(object_errors(value, node, path)) if value.is_a?(Hash)
      if value.is_a?(Array) && node.key?("items")
        value.each_with_index { |item, i| errors.concat(schema_errors(item, node["items"], "#{path}[#{i}]")) }
      end
      if node.key?("anyOf") && node["anyOf"].none? { |alt| schema_errors(value, alt, path).empty? }
        errors << "#{path}: matches no anyOf alternative"
      end
      errors
    end

    def object_errors(value, node, path)
      errors = (node["required"] || []).reject { |key| value.key?(key) }.map { |key| "#{path}: missing #{key}" }
      properties = node["properties"] || {}
      value.each do |key, child|
        if properties.key?(key)
          errors.concat(schema_errors(child, properties[key], "#{path}.#{key}"))
        elsif node["additionalProperties"] == false
          errors << "#{path}: unknown property #{key}"
        elsif node["additionalProperties"].is_a?(Hash)
          errors.concat(schema_errors(child, node["additionalProperties"], "#{path}.#{key}"))
        end
      end
      errors
    end

    def type_ok?(value, type)
      case type
      when "object" then value.is_a?(Hash)
      when "array" then value.is_a?(Array)
      when "string" then value.is_a?(String)
      when "number" then value.is_a?(Numeric)
      when "boolean" then [true, false].include?(value)
      else flunk "the validator does not know type #{type.inspect}"
      end
    end

    def format_ok?(value, format)
      case format
      when "uri" then URI.parse(value).absolute?
      when "email" then value.match?(/\A[^@\s]+@[^@\s]+\.[^@\s]+\z/)
      else flunk "the validator does not know format #{format.inspect}"
      end
    rescue URI::InvalidURIError
      false
    end

    def resolve(ref)
      assert ref.start_with?("#/"), "only local refs are supported: #{ref}"
      ref.delete_prefix("#/").split("/").reduce(schema) { |node, key| node.fetch(key) }
    end

    def keywords_used(node, out = [])
      return out unless node.is_a?(Hash)

      node.each do |key, child|
        out << key
        case key
        when "properties" then child.each_value { |sub| keywords_used(sub, out) }
        when "items", "additionalProperties" then keywords_used(child, out)
        when "anyOf" then child.each { |sub| keywords_used(sub, out) }
        end
      end
      out
    end

    # -- the validator itself is honest ----------------------------------------

    def test_the_validator_implements_every_keyword_the_vendored_schema_uses
      unknown = keywords_used(schema).uniq - KEYWORDS - ANNOTATIONS
      assert_empty unknown, "the vendored schema uses keywords this test does not check"
    end

    def test_the_validator_rejects_what_the_schema_forbids
      broken = manifest.merge("manifest_version" => "9.9", "surprise" => 1)
      broken["server"] = manifest["server"].merge("type" => "docker")
      broken["author"] = { "url" => "not a uri" }
      errors = schema_errors(broken, schema)
      assert(errors.any? { |e| e.include?("manifest_version") })
      assert(errors.any? { |e| e.include?("unknown property surprise") })
      assert(errors.any? { |e| e.include?("server.type") })
      assert(errors.any? { |e| e.include?("author: missing name") })
      assert(errors.any? { |e| e.include?("author.url") })
    end

    # -- the manifest ----------------------------------------------------------

    def test_the_manifest_validates_against_the_vendored_schema
      assert_empty schema_errors(manifest, schema)
      # The one rule outside the JSON Schema (upstream's Zod refinement).
      assert manifest.key?("manifest_version") || manifest.key?("dxt_version")
      assert_equal "0.3", manifest.fetch("manifest_version")
    end

    def test_the_version_and_image_tag_ride_the_release_version_line
      assert_equal Nabu::VERSION, manifest.fetch("version")
      server_json = JSON.parse(File.read(File.join(ROOT, "server.json")))
      assert_equal server_json.fetch("version"), manifest.fetch("version")
      config = manifest.dig("server", "mcp_config")
      assert_equal [image], config.fetch("args"), "the launcher gets the released tag, never :latest"
      assert_equal ["run", "-i", "--rm", image], config.dig("platform_overrides", "win32", "args")
    end

    def test_the_public_name_is_the_ruled_one
      assert_equal "nabu-ancient-corpora", manifest.fetch("name")
      assert_equal "Nabu", manifest.fetch("display_name")
    end

    def test_the_description_says_plainly_that_docker_is_required
      assert_match(/requires Docker/i, manifest.fetch("description"))
      assert_match(/Docker/, manifest.fetch("long_description"))
    end

    def test_the_declared_tools_are_the_servers_own
      assert_equal(Nabu::MCP::Tools::TOOLS.keys, manifest.fetch("tools").map { |tool| tool.fetch("name") })
      manifest.fetch("tools").each do |tool|
        assert_equal Nabu::MCP::Tools::TOOLS.fetch(tool["name"]).fetch(:title), tool.fetch("description")
      end
    end

    # -- the files the manifest points at ------------------------------------

    def test_the_entry_point_is_an_executable_posix_launcher_that_runs_the_image
      entry = File.join(BUNDLE, manifest.dig("server", "entry_point"))
      assert_equal "binary", manifest.dig("server", "type")
      assert File.executable?(entry), "the format's validator refuses a non-executable binary entry point"
      assert_equal "${__dirname}/#{manifest.dig('server', 'entry_point')}",
                   manifest.dig("server", "mcp_config", "command")
      script = File.read(entry)
      assert script.start_with?("#!/bin/sh\n")
      assert_includes script, 'exec docker run -i --rm "$@"'
      assert_match(/Docker is required/, script, "a missing docker gets one plain line on stderr")
      assert_equal "docker", manifest.dig("server", "mcp_config", "platform_overrides", "win32", "command")
    end

    def test_the_icon_is_a_local_png
      icon = File.join(BUNDLE, manifest.fetch("icon"))
      assert_equal "\x89PNG".b, File.binread(icon, 4)
    end

    def test_the_bundle_directory_holds_only_what_the_bundle_ships
      files = Dir.glob("**/*", File::FNM_DOTMATCH, base: BUNDLE)
                 .reject { |rel| File.directory?(File.join(BUNDLE, rel)) }
      assert_equal ["icon.png", "manifest.json", manifest.dig("server", "entry_point")].sort, files.sort
    end

    # -- the release workflow builds and attaches it --------------------------

    def test_the_release_workflow_packs_validates_and_attaches_the_bundle
      workflow = YAML.safe_load_file(File.join(ROOT, ".github", "workflows", "demo-release.yml"))
      assert_includes workflow.dig(true, "workflow_dispatch", "inputs", "jobs", "options"), "bundle"
      job = workflow.dig("jobs", "bundle")
      refute_nil job, "the release workflow has a bundle job"
      assert_equal "write", job.dig("permissions", "contents"), "attaching a release asset needs contents: write"
      run = job.fetch("steps").filter_map { |step| step["run"] }.join("\n")
      assert_match(/mcpb@\$\{MCPB_CLI_VERSION\}" validate mcpb/, run)
      assert_match(/mcpb@\$\{MCPB_CLI_VERSION\}" pack mcpb/, run)
      assert_match(/gh release upload/, run)
      assert_match(/\A\d+\.\d+\.\d+\z/, job.dig("env", "MCPB_CLI_VERSION"), "the CLI is pinned to an exact version")
    end
  end
end
