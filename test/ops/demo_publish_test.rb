# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "json"
require "yaml"
require "stringio"
require "nabu/ops/demo_publish"
require "nabu/mcp/tools"

module Ops
  # Nabu::Ops::DemoPublish — the LOCAL half of the demo-image rail
  # (`rake demo:publish`): the slice needs this box's full library, so
  # GitHub-hosted CI can never build the image; it only pulls and smokes it
  # (Smoke) and publishes server.json to the MCP Registry. Tests pin the
  # command assembly and the stdio smoke's protocol order; nothing here
  # runs docker.
  class DemoPublishTest < Minitest::Test
    P = Nabu::Ops::DemoPublish
    ROOT = File.expand_path("../..", __dir__)

    # +census+: true writes a census cut for +version+; a Hash is written
    # verbatim; false/nil writes none.
    def with_project(version: "1.2.3", identifier: nil, census: true)
      Dir.mktmpdir("demo-publish") do |dir|
        root = File.join(dir, "repo")
        slice = File.join(dir, "slice")
        FileUtils.mkdir_p([root, slice])
        identifier ||= "#{P::IMAGE}:#{version}"
        server = { "name" => P::SERVER_NAME, "version" => version,
                   "packages" => [{ "registryType" => "oci", "identifier" => identifier }] }
        File.write(File.join(root, "server.json"), JSON.generate(server))
        census = { "schema" => 1, "nabu_version" => version } if census == true
        File.write(File.join(slice, "demo-census.json"), JSON.generate(census)) if census
        yield root, slice
      end
    end

    # -- publish: the one buildx command ---------------------------------------

    def test_publish_argv_builds_the_demo_target_multi_arch_with_both_tags_and_pushes
      with_project do |root, slice|
        argv = P.publish_argv(root: root, slice: slice, nabu_version: "1.2.3")

        assert_equal %w[docker buildx build], argv.first(3)
        assert_equal "demo", argv[argv.index("--target") + 1]
        assert_equal "demo-slice=#{slice}", argv[argv.index("--build-context") + 1]
        assert_equal "linux/amd64,linux/arm64", argv[argv.index("--platform") + 1],
                     "an arm64-only image fails every amd64 host (GitHub runners, Render, Koyeb, most laptops)"
        tags = argv.each_index.select { |i| argv[i] == "-t" }.map { |i| argv[i + 1] }
        assert_equal ["#{P::IMAGE}:1.2.3", "#{P::IMAGE}:latest"], tags
        assert_includes argv, "--push"
        assert_equal root, argv.last, "the build context is the repo root"
      end
    end

    def test_publish_argv_takes_a_named_builder_and_custom_platforms
      with_project do |root, slice|
        argv = P.publish_argv(root: root, slice: slice, builder: "nabu-multi", platforms: ["linux/arm64"],
                              nabu_version: "1.2.3")

        assert_equal "nabu-multi", argv[argv.index("--builder") + 1]
        assert_equal "linux/arm64", argv[argv.index("--platform") + 1]
      end
    end

    # One version line (owner-ruled 2026-11-07): the demo image's number IS
    # the Nabu release number. A server.json left behind by the release
    # bump cannot build an image.
    def test_the_image_version_is_release_synced_to_the_checkout
      with_project(version: "1.2.3", identifier: "#{P::IMAGE}:1.2.3") do |root, slice|
        error = assert_raises(P::Refused) { P.publish_argv(root: root, slice: slice, nabu_version: "9.9.9") }
        assert_match(/release-synced/, error.message)
        assert_match(/1\.2\.3/, error.message)
        assert_match(/9\.9\.9/, error.message)
      end
    end

    def test_the_version_comes_from_server_json_and_must_match_its_oci_identifier
      with_project(version: "2.0.0", identifier: "#{P::IMAGE}:1.0.0") do |root, slice|
        error = assert_raises(P::Refused) { P.publish_argv(root: root, slice: slice) }
        assert_match(/1\.0\.0.*2\.0\.0|2\.0\.0.*1\.0\.0/, error.message)
      end
    end

    def test_an_unfinished_slice_is_refused_before_docker_runs
      with_project(census: false) do |root, slice|
        error = assert_raises(P::Refused) { P.publish_argv(root: root, slice: slice) }
        assert_match(/demo-census\.json/, error.message)
        assert_match(/rake demo:build/, error.message)
      end
    end

    # A kept tmp/demo from the previous release must never be baked into
    # the new image: the slice's census names the release it was cut for.
    def test_a_slice_cut_for_another_release_is_refused
      with_project(version: "1.8.0", census: { "nabu_version" => "1.7.0" }) do |root, slice|
        error = assert_raises(P::Refused) { P.publish_argv(root: root, slice: slice, nabu_version: "1.8.0") }
        assert_match(/1\.7\.0/, error.message)
        assert_match(/1\.8\.0/, error.message)
        assert_match(/run rake demo:build to re-cut the slice/, error.message)
      end
    end

    def test_a_slice_cut_for_this_release_builds_the_argv
      with_project(version: "1.8.0", census: { "nabu_version" => "1.8.0" }) do |root, slice|
        argv = P.publish_argv(root: root, slice: slice, nabu_version: "1.8.0")

        assert_includes argv, "#{P::IMAGE}:1.8.0"
      end
    end

    def test_a_census_without_a_version_is_refused
      with_project(version: "1.8.0", census: { "schema" => 1 }) do |root, slice|
        error = assert_raises(P::Refused) { P.publish_argv(root: root, slice: slice, nabu_version: "1.8.0") }
        assert_match(/nabu_version/, error.message)
        assert_match(/rake demo:build/, error.message)
      end
    end

    def test_publish_runs_the_assembled_command_through_the_runner
      with_project do |root, slice|
        seen = []
        P.publish!(root: root, slice: slice, runner: ->(*argv) { seen << argv }, nabu_version: "1.2.3")

        assert_equal [P.publish_argv(root: root, slice: slice, nabu_version: "1.2.3")], seen
      end
    end

    # The public name (owner ruling): the registry id and the GHCR image
    # both carry nabu-ancient-corpora; the retired nabu-demo id survives
    # only in a dated news post, the never-released nabu-ancient-texts
    # nowhere but this guard. The listing
    # and image re-mint at the next release, so every in-tree surface must
    # already agree on this name.
    def test_the_public_name_is_nabu_ancient_corpora
      assert_equal "ghcr.io/arvicco/nabu-ancient-corpora", P::IMAGE
      assert_equal "io.github.arvicco/nabu-ancient-corpora", P::SERVER_NAME
      workflow = File.read(File.join(ROOT, ".github", "workflows", "demo-release.yml"))
      surfaces = %w[server.json Dockerfile render.yaml site/docker-mcp-catalog.yaml]
                 .to_h { |path| [path, File.read(File.join(ROOT, path))] }
      surfaces["demo-release.yml"] = workflow
      surfaces.each do |name, text|
        refute_includes text, "nabu-demo", "#{name} still names the retired public id"
      end
      %w[server.json Dockerfile render.yaml site/docker-mcp-catalog.yaml site/_data/mcp.yml
         .github/workflows/demo-release.yml README.md llms-install.md SECURITY.md docs/mcp.md docs/ops.md
         eval/demo/README.md script/demo-smoke Rakefile lib/nabu/ops/demo_eval.rb lib/nabu/ops/site_data.rb]
        .each do |path|
          refute_includes File.read(File.join(ROOT, path)), "nabu-ancient-texts",
                          "#{path} still names the superseded public id"
        end
      assert_includes workflow, "ghcr.io/arvicco/nabu-ancient-corpora:latest"
    end

    def test_the_repo_server_json_names_the_published_image_and_label
      server = JSON.parse(File.read(File.join(ROOT, "server.json")))
      assert_equal P::SERVER_NAME, server.fetch("name")
      assert_equal "#{P::IMAGE}:#{server.fetch('version')}", server.dig("packages", 0, "identifier")
      assert_includes File.read(File.join(ROOT, "Dockerfile")),
                      %(io.modelcontextprotocol.server.name="#{P::SERVER_NAME}"),
                      "the registry verifies OCI ownership by this label"
      assert_operator server.fetch("description").length, :<=, 100,
                      "the MCP Registry refuses (422) a description over 100 characters"
    end

    # -- the release workflow's shape ---------------------------------------

    def workflow
      YAML.safe_load_file(File.join(ROOT, ".github", "workflows", "demo-release.yml"))
    end

    def test_the_release_workflow_never_runs_on_push_or_pull_request
      triggers = workflow.fetch(true).keys # YAML 1.1 reads the bare `on:` key as true
      assert_equal %w[release workflow_dispatch], triggers.sort
      assert_includes workflow.dig(true, "workflow_dispatch", "inputs", "jobs", "options"), "registry-publish",
                      "registry-publish must be dispatchable alone"
    end

    def test_registry_publish_has_oidc_and_every_action_is_sha_pinned
      jobs = workflow.fetch("jobs")
      assert_equal "write", jobs.dig("registry-publish", "permissions", "id-token")
      uses = jobs.values.flat_map { |job| job.fetch("steps").filter_map { |step| step["uses"] } }
      refute_empty uses
      uses.each { |ref| assert_match(/@[0-9a-f]{40}\z/, ref, "third-party actions pin a full commit SHA") }
      run = jobs.dig("registry-publish", "steps").filter_map { |step| step["run"] }.join("\n")
      assert_match(/mcp-publisher login github-oidc/, run)
      assert_match(%r{mcp-publisher publish \./server\.json}, run)
    end

    # Once server.json offers the one-file bundle, the listing waits for the
    # release runbook's test install: the release event no longer publishes
    # it, a hand-fired run (workflow_dispatch) does. Until then the release
    # event publishes as before.
    def test_a_listing_that_offers_the_bundle_is_not_published_by_the_release_event
      steps = workflow.dig("jobs", "registry-publish", "steps")
      gate = steps.find { |step| step["id"] == "gate" }
      refute_nil gate, "registry-publish has a gate step"
      assert_match(/registryType == "mcpb"/, gate.fetch("run"), "the gate reads the bundle off server.json")
      assert_match(/EVENT/, gate.fetch("run"))
      assert_equal "${{ github.event_name }}", gate.dig("env", "EVENT")
      gated = steps.drop(steps.index(gate) + 1)
      listed = gated.find { |step| step["id"] == "listed" }
      assert_equal "steps.gate.outputs.publish == 'true'", listed["if"],
                   "every publishing step sits behind the gate (they all key off the listed check)"
      gated.drop(gated.index(listed) + 1).each do |step|
        assert_equal "steps.listed.outputs.listed == 'false'", step["if"], step["name"]
      end
    end

    def test_the_image_smoke_initializes_first_through_the_shared_smoke
      steps = workflow.dig("jobs", "image-smoke", "steps").filter_map { |step| step["run"] }.join("\n")
      assert_match(/docker pull/, steps)
      assert_match(%r{script/demo-smoke}, steps)
      smoke = workflow.dig("jobs", "image-smoke", "steps").find { |step| step["run"].to_s.include?("demo-smoke") }
      assert_includes smoke.dig("env", "EXPECT"), "--expect-tools",
                      "on a release the image must serve the tools its listings declare"
      assert_includes smoke.dig("env", "EXPECT"), "github.event_name == 'release'"
    end

    # -- preflight: the owner's ONE command carries its own checks --------------

    def docker_config(auths: {}, helpers: nil)
      JSON.generate({ "auths" => auths }.tap { |c| c["credHelpers"] = helpers if helpers })
    end

    def test_ghcr_auth_is_read_from_the_docker_config
      assert P::Preflight.authed?(config: docker_config(auths: { "ghcr.io" => {} }))
      assert P::Preflight.authed?(config: docker_config(auths: { "https://ghcr.io" => {} }))
      assert P::Preflight.authed?(config: docker_config(helpers: { "ghcr.io" => "osxkeychain" }))
      refute P::Preflight.authed?(config: docker_config(auths: { "https://index.docker.io/v1/" => {} }))
      refute P::Preflight.authed?(config: nil)
      refute P::Preflight.authed?(config: "not json")
    end

    BUILDX_DOCKER_ONLY = <<~LS
      NAME/NODE     DRIVER/ENDPOINT   STATUS    BUILDKIT   PLATFORMS
      default*      docker
       \\_ default   \\_ default       running   v0.17.0    linux/arm64
    LS

    BUILDX_CONTAINER_CURRENT = <<~LS
      NAME/NODE       DRIVER/ENDPOINT     STATUS    BUILDKIT   PLATFORMS
      multi*          docker-container
       \\_ multi0     \\_ desktop-linux   running   v0.17.0    linux/arm64, linux/amd64
      default         docker
       \\_ default    \\_ default         running   v0.17.0    linux/arm64
    LS

    BUILDX_NABU_EXISTS = <<~LS
      NAME/NODE          DRIVER/ENDPOINT     STATUS     BUILDKIT   PLATFORMS
      default*           docker
       \\_ default       \\_ default         running    v0.17.0    linux/arm64
      nabu-demo          docker-container
       \\_ nabu-demo0    \\_ desktop-linux   inactive
    LS

    def test_builder_choice_is_nil_when_the_current_builder_is_docker_container
      assert_nil P::Preflight.builder_choice(BUILDX_CONTAINER_CURRENT),
                 "a current docker-container builder already emits multi-platform"
    end

    def test_builder_choice_reuses_an_existing_nabu_demo_builder
      assert_equal P::Preflight::BUILDER_NAME, P::Preflight.builder_choice(BUILDX_NABU_EXISTS)
    end

    def test_builder_choice_asks_for_a_create_on_a_classic_docker_only_box
      assert_equal :create, P::Preflight.builder_choice(BUILDX_DOCKER_ONLY),
                   "the plain docker driver on Apple Silicon is what produced an arm64-only public image"
    end

    # A stopped daemon used to surface as a raw Nabu::Shell::Error stack
    # from deep inside builder creation; it is now one plain line, first.
    def test_ensure_refuses_plainly_when_the_docker_daemon_is_down
      calls = []
      error = assert_raises(P::Refused) do
        P::Preflight.ensure!(config: docker_config,
                             daemon: -> { false },
                             login: -> { calls << :login },
                             buildx_ls: lambda {
                               calls << :ls
                               BUILDX_DOCKER_ONLY
                             },
                             create: ->(name) { calls << [:create, name] },
                             log: StringIO.new)
      end

      assert_match(/docker daemon is not running/i, error.message)
      assert_match(/start Docker/, error.message)
      assert_equal 1, error.message.lines.size, "one plain line, no stack"
      assert_empty calls, "nothing else is probed against a dead daemon"
    end

    def test_ensure_logs_in_and_creates_the_builder_only_when_needed
      calls = []
      builder = P::Preflight.ensure!(config: docker_config, daemon: -> { true },
                                     login: -> { calls << :login },
                                     buildx_ls: -> { BUILDX_DOCKER_ONLY },
                                     create: ->(name) { calls << [:create, name] },
                                     log: StringIO.new)

      assert_equal P::Preflight::BUILDER_NAME, builder
      assert_equal [:login, [:create, P::Preflight::BUILDER_NAME]], calls
    end

    def test_ensure_is_a_no_op_when_authed_with_a_capable_builder
      calls = []
      builder = P::Preflight.ensure!(config: docker_config(auths: { "ghcr.io" => {} }), daemon: -> { true },
                                     login: -> { calls << :login },
                                     buildx_ls: -> { BUILDX_CONTAINER_CURRENT },
                                     create: ->(name) { calls << [:create, name] },
                                     log: StringIO.new)

      assert_nil builder
      assert_empty calls
    end

    # -- post-push verification: the tags must be real multi-arch indexes ------

    def index_json(archs)
      JSON.generate("mediaType" => "application/vnd.oci.image.index.v1+json",
                    "manifests" => archs.map { |a| { "platform" => { "architecture" => a } } })
    end

    def test_verify_index_accepts_a_two_arch_index_and_ignores_attestation_manifests
      archs = P.verify_index!(index_json(%w[amd64 arm64 unknown]), image: "img:tag")

      assert_equal %w[amd64 arm64], archs
    end

    def test_verify_index_rejects_a_single_arch_index
      error = assert_raises(P::SmokeFailed) { P.verify_index!(index_json(%w[arm64]), image: "img:tag") }
      assert_match(/img:tag/, error.message)
      assert_match(/amd64/, error.message)
    end

    def test_verify_index_rejects_a_plain_single_platform_manifest
      raw = JSON.generate("mediaType" => "application/vnd.oci.image.manifest.v1+json", "config" => {})
      assert_raises(P::SmokeFailed) { P.verify_index!(raw, image: "img:tag") }
    end

    def test_verify_pushed_inspects_the_version_tag_and_latest
      with_project do |root, _slice|
        seen = []
        images = P.verify_pushed!(root: root, log: StringIO.new, nabu_version: "1.2.3",
                                  inspector: lambda { |image|
                                    seen << image
                                    index_json(%w[amd64 arm64])
                                  })

        assert_equal ["#{P::IMAGE}:1.2.3", "#{P::IMAGE}:latest"], seen
        assert_equal seen, images
      end
    end

    # -- the anonymous pull: the tags must be PUBLIC, not just pushed ---------
    #
    # GHCR creates a new package PRIVATE. The verify and the smoke above
    # both run under the pusher's own login, so a private package passes
    # them; only a credential-less registry read proves the public install
    # command works. WebMock stands in for ghcr.io.

    REPO = "arvicco/nabu-ancient-corpora"
    TOKEN_URL = "https://ghcr.io/token"
    SETTINGS_URL = "https://github.com/users/arvicco/packages/container/nabu-ancient-corpora/settings"

    def stub_token(status: 200, body: JSON.generate("token" => "anon-token"))
      stub_request(:get, TOKEN_URL)
        .with(query: { "service" => "ghcr.io", "scope" => "repository:#{REPO}:pull" })
        .to_return(status: status, body: body, headers: { "Content-Type" => "application/json" })
    end

    def stub_manifest(tag, status: 200)
      stub_request(:get, "https://ghcr.io/v2/#{REPO}/manifests/#{tag}")
        .with(headers: { "Authorization" => "Bearer anon-token" })
        .to_return(status: status, body: status == 200 ? index_json(%w[amd64 arm64]) : '{"errors":[]}')
    end

    def check_public(root, **)
      P::PublicPull.check!(root: root, http: Faraday.new, log: StringIO.new, nabu_version: "1.2.3", **)
    end

    def test_public_pull_passes_when_both_tags_answer_anonymously
      with_project do |root, _slice|
        stub_token
        version = stub_manifest("1.2.3")
        latest = stub_manifest("latest")

        assert_equal ["#{P::IMAGE}:1.2.3", "#{P::IMAGE}:latest"], check_public(root)
        assert_requested version
        assert_requested latest
      end
    end

    def test_public_pull_asks_for_the_oci_index_without_credentials
      with_project do |root, _slice|
        stub_token
        stub_manifest("1.2.3")
        stub_manifest("latest")
        check_public(root)

        assert_requested(:get, "https://ghcr.io/v2/#{REPO}/manifests/latest") do |request|
          request.headers["Accept"].to_s.include?("application/vnd.oci.image.index.v1+json")
        end
        assert_not_requested(:get, TOKEN_URL, headers: { "Authorization" => /.+/ })
      end
    end

    def test_a_private_package_fails_with_the_settings_url_and_says_the_image_is_pushed
      [401, 403].each do |status|
        WebMock.reset!
        with_project do |root, _slice|
          stub_token
          stub_manifest("1.2.3", status: status)
          error = assert_raises(P::NotPublic) { check_public(root, after_push: true) }

          assert_includes error.message, SETTINGS_URL
          assert_includes error.message, "Change visibility → Public"
          assert_includes error.message, "HTTP #{status}"
          assert_match(/image IS pushed/, error.message)
          assert_match(/rake demo:public/, error.message, "the re-check is its own cheap task")
        end
      end
    end

    def test_a_token_endpoint_refusal_is_the_private_package_case
      with_project do |root, _slice|
        stub_token(status: 403, body: '{"errors":[{"code":"DENIED"}]}')
        error = assert_raises(P::NotPublic) { check_public(root) }

        assert_includes error.message, SETTINGS_URL
        assert_match(/token.*HTTP 403/, error.message)
      end
    end

    def test_a_token_endpoint_failure_is_reported_not_crashed_on
      with_project do |root, _slice|
        stub_request(:get, TOKEN_URL).with(query: hash_including({})).to_timeout
        error = assert_raises(P::NotPublic) { check_public(root) }
        assert_match(/token endpoint/i, error.message)

        WebMock.reset!
        stub_token(status: 200, body: "<html>not json</html>")
        error = assert_raises(P::NotPublic) { check_public(root) }
        assert_match(/no token/i, error.message)

        WebMock.reset!
        stub_token(status: 502, body: "bad gateway")
        error = assert_raises(P::NotPublic) { check_public(root) }
        assert_match(/HTTP 502/, error.message)
        assert_match(/rake demo:public/, error.message)
      end
    end

    def test_the_standalone_check_does_not_claim_a_push_it_never_saw
      with_project do |root, _slice|
        stub_token
        stub_manifest("1.2.3", status: 404)
        error = assert_raises(P::NotPublic) { check_public(root) }

        refute_match(/image IS pushed/, error.message)
        assert_includes error.message, SETTINGS_URL
      end
    end

    def test_the_settings_url_derives_from_the_image_name
      assert_equal SETTINGS_URL, P::PublicPull.settings_url(P::IMAGE)
    end

    # -- smoke: initialize FIRST, then tools/list, then one real call -----------

    # A scripted stand-in for the docker stdio session.
    class FakeSession
      attr_reader :written

      def initialize(replies)
        @replies = replies
        @written = []
      end

      def write_line(line) = @written << JSON.parse(line)

      def read_line = JSON.generate(@replies.shift)
    end

    def good_replies
      [
        { "jsonrpc" => "2.0", "id" => 1,
          "result" => { "protocolVersion" => "2025-11-25", "serverInfo" => { "name" => "nabu", "version" => "9" } } },
        { "jsonrpc" => "2.0", "id" => 2,
          "result" => { "tools" => [{ "name" => "nabu_search" }, { "name" => "nabu_status" }] } },
        { "jsonrpc" => "2.0", "id" => 3,
          "result" => { "content" => [{ "type" => "text", "text" => "library ok" }], "isError" => false } }
      ]
    end

    def run_smoke(replies, **)
      session = FakeSession.new(replies)
      argv_seen = nil
      opener = lambda do |*argv, &blk|
        argv_seen = argv
        blk.call(session)
      end
      result = P::Smoke.run!(image: "img:tag", session: opener, **)
      [result, session, argv_seen]
    end

    def test_smoke_initializes_before_listing_tools
      result, session, = run_smoke(good_replies)

      assert_equal(%w[initialize notifications/initialized tools/list tools/call],
                   session.written.map { |m| m["method"] })
      refute session.written[1].key?("id"), "notifications/initialized is a notification (no id)"
      assert_equal "nabu_status", session.written[3].dig("params", "name")
      assert_equal %w[nabu_search nabu_status], result.tools
      assert_equal "nabu 9", result.server
      assert_equal "2025-11-25", result.protocol
    end

    def test_smoke_runs_docker_interactive_with_extra_args_before_the_image
      _, _, argv = run_smoke(good_replies, docker_args: ["--memory=512m"])

      assert_equal ["docker", "run", "-i", "--rm", "--memory=512m", "img:tag"], argv
    end

    def test_smoke_fails_loudly_on_an_rpc_error
      replies = good_replies
      replies[1] = { "jsonrpc" => "2.0", "id" => 2, "error" => { "code" => -32_600, "message" => "initialize first" } }
      error = assert_raises(P::SmokeFailed) { run_smoke(replies) }
      assert_match(%r{tools/list.*initialize first}, error.message)
    end

    def test_smoke_fails_on_an_empty_tool_list
      replies = good_replies
      replies[1] = { "jsonrpc" => "2.0", "id" => 2, "result" => { "tools" => [] } }
      assert_raises(P::SmokeFailed) { run_smoke(replies) }
    end

    def test_smoke_fails_when_the_status_call_reports_an_error
      replies = good_replies
      replies[2]["result"]["isError"] = true
      error = assert_raises(P::SmokeFailed) { run_smoke(replies) }
      assert_match(/nabu_status/, error.message)
    end

    # The listings (the bundle manifest, Docker's catalogue file) declare
    # the tools; an image that serves fewer — a stale slice or a stale
    # build under the release's tag — fails the smoke, naming them.
    def test_smoke_fails_when_the_image_serves_other_tools_than_declared
      error = assert_raises(P::SmokeFailed) do
        run_smoke(good_replies, expected_tools: %w[nabu_search nabu_status nabu_freq nabu_list])
      end
      assert_match(/missing: nabu_freq, nabu_list/, error.message)
      result, = run_smoke(good_replies, expected_tools: %w[nabu_status nabu_search])
      assert_equal %w[nabu_search nabu_status], result.tools
    end

    def test_the_declared_tools_are_read_from_the_bundle_manifest
      assert_equal Nabu::MCP::Tools::TOOLS.keys, P::Smoke.declared_tools(root: ROOT)
    end

    def test_smoke_fails_on_a_mismatched_response_id
      replies = good_replies
      replies[0]["id"] = 7
      assert_raises(P::SmokeFailed) { run_smoke(replies) }
    end

    # -- load path -------------------------------------------------------------

    # The Rakefile requires ONLY this file (`require_relative
    # "lib/nabu/ops/demo_publish"`), so every constant its default kwargs
    # reach — Nabu::VERSION included — must be required by the file
    # itself. The suite's test_helper loads everything and masks a
    # missing require; a clean subprocess reproduces the Rakefile's path.
    # Regression: v1.8.0 release day, `rake demo:publish` died with
    # `uninitialized constant Nabu::VERSION` at the publish_argv call.
    def test_the_file_is_self_sufficient_on_the_rakefile_load_path
      file = File.join(ROOT, "lib/nabu/ops/demo_publish.rb")
      script = <<~RUBY
        require #{file.dump}
        begin
          Nabu::Ops::DemoPublish.publish_argv(root: "/nonexistent", slice: "/nonexistent")
        rescue Nabu::Ops::DemoPublish::Refused
          # expected: the kwarg defaults (Nabu::VERSION among them) resolved
        end
      RUBY
      out = IO.popen([RbConfig.ruby, "-e", script], err: %i[child out], &:read)
      assert Process.last_status.success?, "demo_publish.rb is not loadable standalone:\n#{out}"
    end
  end
end
