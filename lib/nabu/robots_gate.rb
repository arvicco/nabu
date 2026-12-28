# frozen_string_literal: true

require "uri"

require_relative "errors"
require_relative "robots_txt"
require_relative "version"

module Nabu
  # The robots check of the shared fetch layer: while a source's fetch runs
  # (RobotsGate.during, opened by the sync's one fetch seam and by the
  # paced-crawl runner), every request RedirectFollow sends is checked
  # against its host's robots file BEFORE it goes out. The file is read
  # once per host per run (`<scheme>://<host>/robots.txt`, through the
  # caller's own connection, under the library's User-Agent) and kept for
  # the rest of the run.
  #
  # A path the rules binding the library's fetcher disallow (RobotsTxt:
  # the `*` group, or a group naming "nabu"; a group naming only AI
  # crawlers never binds) is REFUSED with one plain sentence — a
  # RobotsGate::Refused, a Nabu::FetchError, naming the host, the path and
  # the robots line — and nothing is requested.
  #
  # The file's own answer is read by RFC 9309 §2.3.1: a 2xx is the file;
  # a 4xx means no file, so nothing is disallowed; a 5xx or a failed
  # connection (after RedirectFollow's bounded transient retry) means the
  # file could not be read, and the fetch stops there as the RFC says
  # ("MUST assume complete disallow"), naming the failure.
  #
  # A source can be read past its host's robots rules ONLY by an owner's
  # ruling recorded in its registry row (`robots_ruling:` with a reason
  # and a date, Nabu::SourceRegistry); the run then prints one note per
  # disallowing line it passes under that ruling. Without the gate open
  # (a test, a reader command, a probe) RedirectFollow checks nothing.
  class RobotsGate
    # A path the robots rules disallow for the library's fetcher.
    class Refused < Nabu::FetchError; end

    # The owner's recorded ruling for one source (registry `robots_ruling:`).
    Ruling = Data.define(:reason, :date)

    ROBOTS_PATH = "/robots.txt"
    # A file answer (2xx) or a no-file answer (4xx); every other status
    # outside a redirect raises.
    ROBOTS_ACCEPT = [*200..299, *400..499].freeze

    @current = nil
    @lock = Mutex.new

    class << self
      # The gate open for the running fetch, or nil.
      def current = @lock.synchronize { @current }

      # Opens a gate for +slug+'s fetch around the block (the previous gate,
      # if any, is restored after).
      def during(slug:, ruling: nil, say: nil)
        gate = new(slug: slug, ruling: ruling, say: say)
        previous = @lock.synchronize do
          held = @current
          @current = gate
          held
        end
        yield gate
      ensure
        @lock.synchronize { @current = previous }
      end

      # Checks +url+ against the open gate; nothing when none is open.
      def check!(url, http:, headers: {}) = current&.check!(url, http: http, headers: headers)
    end

    attr_reader :slug, :ruling

    def initialize(slug:, ruling: nil, say: nil)
      @slug = slug
      @ruling = ruling
      @say = say
      @files = {}
      @noted = {}
      @lock = Mutex.new
    end

    # Raises Refused when +url+'s path is disallowed for the library's
    # fetcher (and no ruling is recorded); returns nil otherwise.
    def check!(url, http:, headers: {})
      uri = parse(url) or return nil
      return nil if uri.path == ROBOTS_PATH

      origin = origin_of(uri)
      robots = @lock.synchronize { @files[origin] ||= read(origin, http, agent_of(headers)) }
      verdict = robots.verdict(uri.request_uri)
      return nil if verdict.allowed?
      return note_ruling(uri, verdict.rule) if @ruling

      raise Refused, "the robots file of #{uri.host} disallows #{uri.path} for all agents " \
                     "(line #{verdict.rule.line_number}: \"#{verdict.rule.text}\"), so #{@slug}'s fetch " \
                     "stops before requesting it; no robots_ruling is recorded for #{@slug}"
    end

    # The robots file read for +origin+ in this run (a test reads it back).
    def file_for(origin) = @lock.synchronize { @files[origin] }

    private

    def parse(url)
      uri = URI.parse(url.to_s)
      uri if %w[http https].include?(uri.scheme) && uri.host
    rescue URI::InvalidURIError
      nil
    end

    def origin_of(uri)
      default = (uri.scheme == "https" && uri.port == 443) || (uri.scheme == "http" && uri.port == 80)
      "#{uri.scheme}://#{uri.host}#{":#{uri.port}" unless default}"
    end

    def read(origin, http, agent)
      response, = Nabu::RedirectFollow.get(
        "#{origin}#{ROBOTS_PATH}", http: http, error: Nabu::FetchError, accept: ROBOTS_ACCEPT,
                                   headers: { "User-Agent" => agent }, robots: false,
                                   tries: Nabu::RedirectFollow::TRANSIENT_TRIES
      )
      return RobotsTxt.unrestricted unless (200..299).cover?(response.status)

      RobotsTxt.parse(response.body.to_s.dup.force_encoding(Encoding::UTF_8).scrub)
    rescue Nabu::FetchError => e
      raise Refused, "the robots file of #{URI.parse(origin).host} could not be read (#{e.message}), so " \
                     "#{@slug}'s fetch stops before its first request there"
    end

    # The robots file is asked for under the caller's own User-Agent (the
    # agent the host sees on the request itself).
    def agent_of(headers)
      headers.find { |key, _| key.to_s.casecmp?("user-agent") }&.last ||
        "#{RobotsTxt::AGENT_TOKEN}/#{Nabu::VERSION}"
    end

    def note_ruling(uri, rule)
      key = [uri.host, rule.line_number]
      return nil if @noted.key?(key)

      @noted[key] = true
      @say&.call("robots: #{uri.host} disallows #{uri.path} (line #{rule.line_number}: \"#{rule.text}\"); " \
                 "read under the ruling of #{@ruling.date} recorded for #{@slug}: #{@ruling.reason}\n")
      nil
    end
  end
end
