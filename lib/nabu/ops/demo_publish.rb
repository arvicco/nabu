# frozen_string_literal: true

require "json"
require_relative "../errors"
require_relative "../shell"
require_relative "../version"

module Nabu
  module Ops
    # The demo-image distribution rail — the half that CANNOT run in
    # GitHub-hosted CI. The image bakes the demo slice (Nabu::DemoBuild,
    # `rake demo:build`), and building that slice needs this box's full
    # library, so the image build + push is ONE local command:
    #
    #   bundle exec rake demo:build      # → tmp/demo (DEMO_OUT overrides)
    #   bundle exec rake demo:publish    # buildx: :<version> + :latest, multi-arch, --push
    #
    # The version is server.json's — the one place it is written — and the
    # build is refused unless server.json's OCI identifier names exactly
    # that tag, so the MCP Registry entry (published from server.json by
    # .github/workflows/demo-release.yml) never points at an image tag that
    # was not pushed. The image is built for amd64 AND arm64: an
    # arm64-only image (what a plain build on Apple Silicon makes) fails to
    # pull on every amd64 host — GitHub's runners, Render, Koyeb, most
    # laptops.
    #
    # Smoke is the other half CI CAN run: pull the public image and speak
    # MCP to it over stdio — initialize FIRST (the server refuses
    # tools/list before it), the initialized notification, tools/list, then
    # one real tools/call (nabu_status) proving the baked library answers.
    # `rake demo:smoke` and script/demo-smoke (the workflow's
    # dependency-free entry point) both run it.
    #
    # Loads only the stdlib + Nabu::Shell, so script/demo-smoke runs on a
    # bare Ruby with no bundle.
    module DemoPublish
      IMAGE = "ghcr.io/arvicco/nabu-ancient-corpora"
      SERVER_NAME = "io.github.arvicco/nabu-ancient-corpora"
      PLATFORMS = %w[linux/amd64 linux/arm64].freeze
      SERVER_JSON = "server.json"
      CENSUS_FILE = "demo-census.json" # Nabu::DemoBuild::CENSUS_FILE (not loaded here)

      # A precondition failed before docker ran.
      class Refused < Nabu::Error; end

      # The image did not answer the MCP smoke correctly.
      class SmokeFailed < Nabu::Error; end

      # server.json's version, checked against its OCI package identifier
      # AND against the checkout's own release number (owner-ruled
      # 2026-11-07: ONE version line — the demo image's number IS the Nabu
      # release number; server.json bumps with CITATION.cff and
      # Nabu::VERSION in the release rail's bump commit, ops §12 step 2).
      def self.version(root:, nabu_version: Nabu::VERSION)
        server = JSON.parse(File.read(File.join(root, SERVER_JSON)))
        version = server.fetch("version")
        identifier = Array(server["packages"]).find { |pkg| pkg["registryType"] == "oci" }&.fetch("identifier", nil)
        expected = "#{IMAGE}:#{version}"
        unless identifier == expected
          raise Refused, "server.json version #{version} but its OCI identifier is #{identifier.inspect} " \
                         "(expected #{expected}) — bump both together"
        end
        if nabu_version && version != nabu_version
          raise Refused, "server.json says #{version} but this checkout is nabu #{nabu_version} — the image " \
                         "version is release-synced (one version line); bump server.json in the release's " \
                         "bump commit before publishing"
        end

        version
      end

      # The one buildx command: demo target, the slice as the named
      # `demo-slice` context, both tags, multi-arch, pushed.
      def self.publish_argv(root:, slice:, platforms: PLATFORMS, builder: nil, nabu_version: Nabu::VERSION)
        unless File.file?(File.join(slice, CENSUS_FILE))
          raise Refused, "#{slice} is not a finished demo slice (no #{CENSUS_FILE}) — run rake demo:build first"
        end

        version = version(root: root, nabu_version: nabu_version)
        check_slice_version!(slice: slice, version: version)
        argv = %w[docker buildx build]
        argv += ["--builder", builder] if builder
        argv + ["--platform", platforms.join(","), "--target", "demo",
                "--build-context", "demo-slice=#{slice}",
                "-t", "#{IMAGE}:#{version}", "-t", "#{IMAGE}:latest",
                "--push", root]
      end

      # The slice must have been cut for THIS release: a kept tmp/demo from
      # the previous release carries its census's older nabu_version, and
      # baking it would ship last release's library under the new tag.
      # Slices predating the census key refuse too.
      def self.check_slice_version!(slice:, version:)
        census = JSON.parse(File.read(File.join(slice, CENSUS_FILE)))
        cut_for = census["nabu_version"] if census.is_a?(Hash)
        unless cut_for
          raise Refused, "#{slice}/#{CENSUS_FILE} carries no nabu_version (a slice from before the key) — " \
                         "run rake demo:build to re-cut the slice"
        end
        return if cut_for == version

        raise Refused, "#{slice} was cut for nabu #{cut_for} but server.json says #{version} — " \
                       "run rake demo:build to re-cut the slice"
      rescue JSON::ParserError => e
        raise Refused, "#{slice}/#{CENSUS_FILE} is not JSON (#{e.message[0, 80]}) — " \
                       "run rake demo:build to re-cut the slice"
      end
      private_class_method :check_slice_version!

      # Run the build + push. +runner+ receives the argv (default: streamed
      # through Nabu::Shell so buildx progress shows live).
      def self.publish!(root:, slice:, runner: nil, log: $stderr, **)
        argv = publish_argv(root: root, slice: slice, **)
        runner ||= ->(*cmd) { Nabu::Shell.stream(*cmd) { |line| log.print(line) } }
        runner.call(*argv)
        argv
      end

      # After the push, both tags must inspect as REAL multi-arch indexes —
      # a single-platform manifest is exactly the failure that shipped an
      # arm64-only public image. Returns the verified image refs.
      def self.verify_pushed!(root:, inspector: nil, log: $stderr, nabu_version: Nabu::VERSION)
        inspector ||= ->(image) { Nabu::Shell.run("docker", "buildx", "imagetools", "inspect", "--raw", image) }
        [version(root: root, nabu_version: nabu_version), "latest"].map do |tag|
          image = "#{IMAGE}:#{tag}"
          archs = verify_index!(inspector.call(image), image: image)
          log.puts "verified #{image}: #{archs.join('+')}"
          image
        end
      end

      # The raw manifest must be an index covering every requested platform
      # (attestation manifests report architecture "unknown" and are ignored).
      def self.verify_index!(raw_manifest, image:, platforms: PLATFORMS)
        data = JSON.parse(raw_manifest)
        archs = Array(data["manifests"]).filter_map { |m| m.dig("platform", "architecture") }.uniq - ["unknown"]
        missing = platforms.map { |p| p.split("/").last } - archs
        return archs if missing.empty?

        shape = archs.empty? ? "a single-platform manifest, not an index" : "an index of #{archs.join('+')} only"
        raise SmokeFailed, "#{image} pushed WITHOUT #{missing.join('+')} (#{shape}) — " \
                           "the builder did not emit multi-arch; re-run rake demo:publish"
      rescue JSON::ParserError => e
        raise SmokeFailed, "#{image}: manifest inspect returned non-JSON (#{e.message[0, 80]})"
      end

      # The preflight that makes `rake demo:publish` the owner's WHOLE act:
      # ghcr auth and a multi-platform builder are checked (and supplied)
      # inside the task, never handed over as setup incantations.
      module Preflight
        BUILDER_NAME = "nabu-demo"

        # ghcr.io credentials, read the way docker resolves them: an auths
        # entry (present even when a credsStore holds the secret) or a
        # per-registry credential helper.
        def self.authed?(config: default_config)
          return false unless config

          data = JSON.parse(config)
          return true if data.fetch("auths", {}).keys.any? { |key| key.include?("ghcr.io") }

          data.fetch("credHelpers", {}).key?("ghcr.io")
        rescue JSON::ParserError
          false
        end

        def self.default_config
          path = File.join(ENV.fetch("DOCKER_CONFIG", File.join(Dir.home, ".docker")), "config.json")
          File.file?(path) ? File.read(path) : nil
        end

        # Reads `docker buildx ls`: an existing BUILDER_NAME wins; a current
        # docker-container builder needs nothing (nil); the classic docker
        # driver alone (what produced the arm64-only image) asks for :create.
        def self.builder_choice(ls_output)
          builders = ls_output.lines.drop(1).filter_map do |line|
            next if line.start_with?(" ") || line.lstrip.start_with?("\\_")

            name, driver = line.split(/\s+/).first(2)
            next unless name

            { name: name.delete_suffix("*"), driver: driver.to_s, current: name.end_with?("*") }
          end
          return BUILDER_NAME if builders.any? { |row| row[:name] == BUILDER_NAME }
          return nil if builders.find { |row| row[:current] }&.fetch(:driver) == "docker-container"

          :create
        end

        DAEMON_DOWN = "the docker daemon is not running — start Docker (or the daemon) and re-run rake demo:publish"

        # Ensure a live daemon, auth + a capable builder; returns the
        # --builder name to pass (nil when the current builder already
        # suffices). The daemon probe comes FIRST: a stopped daemon otherwise
        # dies deep in builder creation as a raw shell-error stack.
        def self.ensure!(config: default_config, log: $stderr, daemon: method(:default_daemon),
                         login: method(:default_login), buildx_ls: method(:default_ls), create: method(:default_create))
          raise Refused, DAEMON_DOWN unless daemon.call

          unless authed?(config: config)
            log.puts "ghcr.io credentials not found — running `docker login ghcr.io` " \
                     "(username: your GitHub login; password: a token with write:packages)"
            login.call
          end
          case (choice = builder_choice(buildx_ls.call))
          when :create
            log.puts "no multi-platform buildx builder — creating docker-container builder #{BUILDER_NAME}"
            create.call(BUILDER_NAME)
            BUILDER_NAME
          else
            choice
          end
        end

        # `docker info` exits nonzero when the client cannot reach the daemon.
        def self.default_daemon
          Nabu::Shell.run("docker", "info")
          true
        rescue Nabu::Shell::Error
          false
        end
        private_class_method :default_daemon

        def self.default_login
          Kernel.system("docker", "login", "ghcr.io") || raise(Refused, "docker login ghcr.io failed")
        end
        private_class_method :default_login

        def self.default_ls = Nabu::Shell.run("docker", "buildx", "ls")
        private_class_method :default_ls

        def self.default_create(name)
          Nabu::Shell.run("docker", "buildx", "create", "--name", name, "--driver", "docker-container", "--bootstrap")
        end
        private_class_method :default_create
      end

      # The pushed tags are not anonymously pullable (or that could not be
      # established) — the public install command would fail.
      class NotPublic < Nabu::Error; end

      # The anonymous-pull proof. GHCR creates every NEW package private,
      # and the verify + smoke above both run under the pusher's own docker
      # login, so a private package passes them — that is how a release once
      # shipped an install command the public could not pull. This check
      # holds no credentials: it asks ghcr.io's token endpoint for an
      # ANONYMOUS pull token, then GETs each tag's manifest (OCI index
      # Accept) with it. Anything but 200 refuses, naming the package
      # settings page where the visibility is flipped. `rake demo:publish`
      # runs it before reporting success; `rake demo:public` runs it alone.
      module PublicPull
        REGISTRY = "ghcr.io"
        TOKEN_URL = "https://ghcr.io/token"
        TIMEOUT_S = 15
        ACCEPT = %w[
          application/vnd.oci.image.index.v1+json application/vnd.oci.image.manifest.v1+json
          application/vnd.docker.distribution.manifest.list.v2+json
          application/vnd.docker.distribution.manifest.v2+json
        ].join(", ")
        PRIVATE_STATUSES = [401, 403, 404].freeze

        # Checks the version tag and :latest; returns the verified refs or
        # raises NotPublic. +after_push+: the caller just pushed (the
        # message then says so — the fix is a settings flip, not a rebuild).
        # +http+: a Faraday connection (default: a fresh one, no
        # credentials of any kind).
        def self.check!(root:, http: nil, log: $stderr, after_push: false, nabu_version: Nabu::VERSION)
          require "faraday" # lazily: script/demo-smoke loads this file on a bare Ruby
          http ||= Faraday.new(request: { timeout: TIMEOUT_S, open_timeout: TIMEOUT_S })
          repo = repository(IMAGE)
          token = anonymous_token(http, repo, after_push: after_push)
          [DemoPublish.version(root: root, nabu_version: nabu_version), "latest"].map do |tag|
            image = "#{IMAGE}:#{tag}"
            check_manifest!(http, repo, tag, token, image: image, after_push: after_push)
            log.puts "public: #{image} pulls anonymously"
            image
          end
        end

        # "ghcr.io/arvicco/nabu-ancient-corpora" → "arvicco/nabu-ancient-corpora"
        def self.repository(image) = image.delete_prefix("#{REGISTRY}/")

        # Where a GHCR container package's visibility is changed.
        def self.settings_url(image)
          owner, package = repository(image).split("/", 2)
          "https://github.com/users/#{owner}/packages/container/#{package}/settings"
        end

        def self.anonymous_token(http, repo, after_push:)
          response = http.get(TOKEN_URL, { "service" => REGISTRY, "scope" => "repository:#{repo}:pull" })
          if PRIVATE_STATUSES.include?(response.status)
            raise NotPublic, not_public("#{IMAGE}: the anonymous pull token was refused (token endpoint " \
                                        "HTTP #{response.status})", after_push: after_push)
          end
          unless response.status == 200
            raise NotPublic, unverified("the token endpoint answered HTTP #{response.status}", after_push: after_push)
          end

          token = JSON.parse(response.body.to_s)["token"]
          return token if token.is_a?(String) && !token.empty?

          raise NotPublic, unverified("the token endpoint answered 200 but carried no token", after_push: after_push)
        rescue JSON::ParserError
          raise NotPublic, unverified("the token endpoint answered 200 but carried no token (non-JSON body)",
                                      after_push: after_push)
        rescue Faraday::Error => e
          raise NotPublic, unverified("the token endpoint was unreachable (#{e.class.name.split('::').last}: " \
                                      "#{e.message[0, 120]})", after_push: after_push)
        end
        private_class_method :anonymous_token

        def self.check_manifest!(http, repo, tag, token, image:, after_push:)
          response = http.get("https://#{REGISTRY}/v2/#{repo}/manifests/#{tag}", nil,
                              { "Authorization" => "Bearer #{token}", "Accept" => ACCEPT })
          return if response.status == 200

          raise NotPublic, not_public("#{image} is NOT anonymously pullable (manifest HTTP #{response.status})",
                                      after_push: after_push)
        rescue Faraday::Error => e
          raise NotPublic, unverified("the manifest read of #{image} failed (#{e.class.name.split('::').last}: " \
                                      "#{e.message[0, 120]})", after_push: after_push)
        end
        private_class_method :check_manifest!

        def self.not_public(cause, after_push:)
          pushed = if after_push
                     "The image IS pushed — only its visibility is wrong, so the fix is a settings flip and " \
                       "re-running `rake demo:public` is cheap (nothing rebuilds)."
                   else
                     "If the tag was pushed, the package is private (GHCR creates every new package private); " \
                       "re-run `rake demo:public` after the fix."
                   end
          "#{cause}. #{pushed} Fix: open #{settings_url(IMAGE)} → Danger Zone → Change visibility → Public. " \
            "Do not create the GitHub release until `rake demo:public` passes."
        end
        private_class_method :not_public

        def self.unverified(cause, after_push:)
          pushed = after_push ? " The image IS pushed;" : ""
          "#{IMAGE}: could not prove an anonymous pull — #{cause}.#{pushed} re-run `rake demo:public` " \
            "(cheap: nothing rebuilds); if it keeps failing, check #{settings_url(IMAGE)} " \
            "(Change visibility → Public)."
        end
        private_class_method :unverified
      end

      # The MCP stdio smoke against a docker image.
      module Smoke
        PROTOCOL_VERSION = "2025-11-25" # Nabu::Mcp::Server::PROTOCOL_VERSION (not loaded here)
        STATUS_TOOL = "nabu_status"

        Result = Data.define(:server, :protocol, :tools, :status_text)

        BUNDLE_MANIFEST = "mcpb/manifest.json"

        # The tools the listings declare: the bundle manifest's list, which
        # the suite holds equal to the server's tool table and to Docker's
        # catalogue file. Stdlib only, so the workflow reads it bare.
        def self.declared_tools(root:)
          JSON.parse(File.read(File.join(root, BUNDLE_MANIFEST))).fetch("tools").map { |tool| tool.fetch("name") }
        end

        # Runs the sequence; returns a Result or raises SmokeFailed.
        # +session+ opens the stdio session (default Nabu::Shell.duplex).
        # +expected_tools+ (names) makes a served list that lacks or adds a
        # tool a failure: the release's image must serve what its listings
        # declare.
        def self.run!(image:, docker_args: [], session: nil, expected_tools: nil)
          argv = ["docker", "run", "-i", "--rm", *docker_args, image]
          session ||= ->(*cmd, &blk) { Nabu::Shell.duplex(*cmd, &blk) }
          session.call(*argv) { |io| converse(io, expected_tools) }
        end

        def self.converse(io, expected_tools)
          init = call(io, 1, "initialize",
                      "protocolVersion" => PROTOCOL_VERSION, "capabilities" => {},
                      "clientInfo" => { "name" => "nabu-demo-smoke", "version" => "1" })
          io.write_line(JSON.generate("jsonrpc" => "2.0", "method" => "notifications/initialized"))
          tools = Array(call(io, 2, "tools/list", {})["tools"]).map { |tool| tool["name"] }
          raise SmokeFailed, "tools/list returned no tools" if tools.empty?

          check_tools!(tools, expected_tools) if expected_tools

          status = call(io, 3, "tools/call", "name" => STATUS_TOOL, "arguments" => {})
          text = Array(status["content"]).filter_map { |part| part["text"] }.join("\n")
          raise SmokeFailed, "#{STATUS_TOOL} reported an error: #{text[0, 300]}" if status["isError"]

          info = init.fetch("serverInfo", {})
          Result.new(server: "#{info['name']} #{info['version']}", protocol: init["protocolVersion"],
                     tools: tools, status_text: text)
        end
        private_class_method :converse

        def self.check_tools!(served, expected)
          missing = expected - served
          extra = served - expected
          return if missing.empty? && extra.empty?

          parts = []
          parts << "missing: #{missing.join(', ')}" unless missing.empty?
          parts << "not declared: #{extra.join(', ')}" unless extra.empty?
          raise SmokeFailed, "the image serves #{served.size} tools, the listings declare #{expected.size} " \
                             "(#{parts.join('; ')}) — a stale image or slice under this tag"
        end
        private_class_method :check_tools!

        def self.call(io, id, method, params)
          io.write_line(JSON.generate("jsonrpc" => "2.0", "id" => id, "method" => method, "params" => params))
          reply = begin
            JSON.parse(io.read_line)
          rescue JSON::ParserError => e
            raise SmokeFailed, "#{method}: non-JSON on stdout (#{e.message[0, 120]})"
          end
          raise SmokeFailed, "#{method}: reply id #{reply['id'].inspect}, expected #{id}" unless reply["id"] == id
          raise SmokeFailed, "#{method}: #{reply.dig('error', 'message') || reply['error']}" if reply.key?("error")

          reply.fetch("result") { raise SmokeFailed, "#{method}: reply carries no result" }
        end
        private_class_method :call
      end
    end
  end
end
