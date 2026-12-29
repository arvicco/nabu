# frozen_string_literal: true

require "uri"
require "yaml"
require "date"

require_relative "errors"
require_relative "robots_txt"
require_relative "version"

module Nabu
  # The robots check of the shared fetch layer: while a source's fetch runs
  # (RobotsGate.during, opened by the sync's one fetch seam and by the
  # paced-crawl runner), every request RedirectFollow sends is checked
  # against its host's robots file BEFORE it goes out. A fetcher that sends
  # a request itself (a POST, a HEAD, a connection wrapper's dance) calls
  # the one public check, RobotsGate.check!, before it; the guard
  # test/robots_gate_coverage_test.rb holds every direct request under
  # lib/nabu/adapters/ and lib/nabu/fetch/ to that. The file is read once
  # per host per run (`<scheme>://<host>/robots.txt`, through the caller's
  # own connection — or the plain connection a wrapper names as
  # #robots_http — under the library's User-Agent) and kept for the rest of
  # the run.
  #
  # A path the rules binding the library's fetcher disallow (RobotsTxt:
  # the `*` group, or a group naming "nabu"; a group naming only AI
  # crawlers never binds) is REFUSED with one plain sentence — a
  # RobotsGate::Refused, a Nabu::FetchError, naming the source, the host,
  # the path, the robots line and where a ruling would be recorded — and
  # nothing is requested.
  #
  # The host's Crawl-delay is honoured: two requests to one host within a
  # run are at least that many seconds apart (each redirect hop and each
  # retry counts as a request). An adapter's own pause counts toward it, so
  # a longer house pace needs no further hold.
  #
  # The file's own answer is read by RFC 9309 §2.3.1: a 2xx is the file;
  # a 4xx means no file, so nothing is disallowed; a 5xx or a failed
  # connection (after RedirectFollow's bounded transient retry) means the
  # file could not be read, and the fetch stops there as the RFC says
  # ("MUST assume complete disallow"), naming the failure.
  #
  # A path can be read past its host's robots rules ONLY by an owner's
  # ruling: recorded for one source in its registry row (`robots_ruling:`
  # with a reason and a date, Nabu::SourceRegistry), or once for a host in
  # config/robots_rulings.yml (HostRuling: the host, the path prefixes it
  # covers, a reason and a date). The run then prints one note per
  # disallowing line it passes under that ruling. Without the gate open
  # (a test, a reader command, a probe) nothing is checked.
  class RobotsGate
    # A path the robots rules disallow for the library's fetcher.
    class Refused < Nabu::FetchError; end

    # The owner's recorded ruling for one source (registry `robots_ruling:`).
    Ruling = Data.define(:reason, :date)

    # The owner's recorded ruling for one host, over the path prefixes it
    # names (config/robots_rulings.yml).
    HostRuling = Data.define(:host, :paths, :reason, :date) do
      def covers?(host, request_uri) = self.host.casecmp?(host) && paths.any? { |path| request_uri.start_with?(path) }

      # The rulings the file at +path+ records (none for an empty file).
      def self.load(path = HostRuling::PATH)
        entries = YAML.safe_load_file(path, permitted_classes: [Date]) || []
        problem = "#{File.basename(path)}: each ruling needs a host, its paths, a reason and a " \
                  "\"YYYY-MM-DD\" date (the owner's ruling it records)"
        raise ValidationError, "#{problem}, got #{entries.inspect}" unless entries.is_a?(Array)

        entries.map { |entry| from_entry(entry) or raise ValidationError, "#{problem}, got #{entry.inspect}" }
      end

      def self.from_entry(entry)
        return nil unless entry.is_a?(Hash)

        host, paths, reason, date = entry.values_at("host", "paths", "reason", "date")
        date = date.iso8601 if date.is_a?(Date)
        return nil unless host.is_a?(String) && !host.strip.empty? && reason.is_a?(String) && !reason.strip.empty?
        return nil unless date.is_a?(String) && date.match?(/\A\d{4}-\d{2}-\d{2}\z/)
        return nil unless paths.is_a?(Array) && !paths.empty?
        return nil unless paths.all? { |path| path.is_a?(String) && path.start_with?("/") }

        new(host: host.strip.downcase, paths: paths, reason: reason.strip, date: date)
      end
    end

    # The host rulings file (shipped empty: no host ruling is given).
    HostRuling::PATH = File.expand_path("../../config/robots_rulings.yml", __dir__)

    ROBOTS_PATH = "/robots.txt"
    # A file answer (2xx) or a no-file answer (4xx); every other status
    # outside a redirect raises.
    ROBOTS_ACCEPT = [*200..299, *400..499].freeze

    # const: the longest Crawl-delay honoured, in seconds. A host asking
    # more (a value of hours or days is seen in the wild, and would stall a
    # run without end) is held at this cap, and the run says so once in
    # its notes rather than obeying the number blindly.
    MAX_CRAWL_DELAY = 60.0

    @current = nil
    @lock = Mutex.new

    class << self
      # The hold between two requests to one host (tests inject one).
      attr_accessor :sleeper

      # The gate open for the running fetch, or nil.
      def current = @lock.synchronize { @current }

      # Opens a gate for +slug+'s fetch around the block (the previous gate,
      # if any, is restored after). +host_rulings+ defaults to the rulings
      # config/robots_rulings.yml records; +sleeper+ and +clock+ (monotonic
      # seconds) pace the Crawl-delay.
      def during(slug:, ruling: nil, say: nil, host_rulings: nil, sleeper: nil, clock: nil)
        gate = new(slug: slug, ruling: ruling, say: say, host_rulings: host_rulings || HostRuling.load,
                   sleeper: sleeper || self.sleeper, clock: clock)
        previous = @lock.synchronize do
          held = @current
          @current = gate
          held
        end
        yield gate
      ensure
        @lock.synchronize { @current = previous }
      end

      # THE check every request of a fetch passes before it goes out:
      # RedirectFollow calls it for each hop, and a fetcher sending a
      # request itself calls it first. Raises Refused for a disallowed
      # path, holds the host's Crawl-delay, and does nothing when no gate
      # is open.
      def check!(url, http:, headers: {}) = current&.check!(url, http: http, headers: headers)
    end

    attr_reader :slug, :ruling

    def initialize(slug:, ruling: nil, say: nil, host_rulings: [], sleeper: nil, clock: nil)
      @slug = slug
      @ruling = ruling
      @say = say
      @host_rulings = host_rulings
      @sleeper = sleeper || ->(seconds) { sleep(seconds) }
      @clock = clock || -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }
      @files = {}
      @noted = {}
      @next_at = {}
      @lock = Mutex.new
    end

    # Raises Refused when +url+'s path is disallowed for the library's
    # fetcher (and no ruling is recorded); else holds the host's
    # Crawl-delay and returns nil.
    def check!(url, http:, headers: {})
      uri = parse(url) or return nil
      return nil if uri.path == ROBOTS_PATH

      origin = origin_of(uri)
      robots = @lock.synchronize { @files[origin] ||= read(origin, http, agent_of(headers)) }
      verdict = robots.verdict(uri.request_uri)
      admit!(uri, verdict) unless verdict.allowed?
      pace!(uri, origin, robots.crawl_delay)
      nil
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

    # A disallowed path passes only under a recorded ruling.
    def admit!(uri, verdict)
      return note_ruling(uri, verdict.rule, @ruling.date, @slug, @ruling.reason) if @ruling

      host_ruling = @host_rulings.find { |candidate| candidate.covers?(uri.host, uri.request_uri) }
      return note_ruling(uri, verdict.rule, host_ruling.date, uri.host, host_ruling.reason) if host_ruling

      raise Refused, "robots: #{@slug}'s fetch stops before requesting #{uri.scheme}://#{uri.host}#{uri.path}: " \
                     "the robots file of #{uri.host} disallows the path #{uri.path} for all agents " \
                     "(line #{verdict.rule.line_number}: \"#{verdict.rule.text}\"); declare `robots_ruling:` in " \
                     "config/sources/#{@slug}.yml with a reason and a date to record a ruling " \
                     "(or one for the host in config/robots_rulings.yml)"
    end

    # Holds until +delay+ seconds have passed since the last request to
    # +origin+ (each request reserves its slot under the lock, so parallel
    # requests to one host queue up; the hold itself runs outside it).
    def pace!(uri, origin, delay)
      return if delay.nil? || delay <= 0

      honoured = [delay, MAX_CRAWL_DELAY].min
      note_cap(uri, delay) if delay > MAX_CRAWL_DELAY
      wait = @lock.synchronize do
        now = @clock.call
        slot = [now, @next_at[origin] || now].max
        @next_at[origin] = slot + honoured
        slot - now
      end
      @sleeper.call(wait) if wait.positive?
    end

    def note_cap(uri, delay)
      return unless first_note?([:cap, uri.host])

      @say&.call("robots: #{uri.host} asks a Crawl-delay of #{format_seconds(delay)} s; #{@slug}'s fetch holds " \
                 "#{format_seconds(MAX_CRAWL_DELAY)} s between its requests there (the most the fetch layer " \
                 "honours)\n")
    end

    # True the first time +key+ is noted in this run.
    def first_note?(key)
      @lock.synchronize do
        next false if @noted.key?(key)

        @noted[key] = true
      end
    end

    def format_seconds(value) = value == value.round ? value.round.to_s : value.to_s

    def read(origin, http, agent)
      http = http.robots_http if http.respond_to?(:robots_http)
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

    def note_ruling(uri, rule, date, holder, reason)
      return nil unless first_note?([uri.host, rule.line_number])

      @say&.call("robots: #{uri.host} disallows #{uri.path} (line #{rule.line_number}: \"#{rule.text}\"); " \
                 "read under the ruling of #{date} recorded for #{holder}: #{reason}\n")
      nil
    end
  end
end
