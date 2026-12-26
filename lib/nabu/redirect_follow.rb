# frozen_string_literal: true

require "uri"
require "time"
require "faraday"

module Nabu
  # The ONE bounded redirect-follow loop behind every plain-HTTP fetch arm
  # (UrlDownload, ZipFetch, FileFetch — extracted from UrlDownload at the
  # 2026-07-18 diorisis incident: figshare's ndownloader 302s EVERY download
  # to an S3 mirror, and the sync fetchers treated any non-200/304 as an
  # error). Hand-rolled deliberately: no redirect middleware ships in the
  # dependency budget.
  #
  # Doctrine (the UrlDownload precedent, now shared):
  # - bounded follow of 301/302/303/307/308, MAX_REDIRECTS hops, honest
  #   errors for the loop cap and for a redirect without a Location;
  # - a relative Location resolves against the CURRENT url (URI.join);
  # - the terminal response is the artifact, but identity (state files, sha
  #   pins, Last-Modified replay) stays keyed to the caller's ORIGINAL url —
  #   mirror targets rotate — which is why the final url is returned beside
  #   the response instead of silently replacing anything;
  # - +headers+ ride EVERY hop: a conditional GET's If-Modified-Since must
  #   reach the mirror, and upstream may answer 304 at the first hop
  #   (pre-redirect) or at the last — callers put 304 in +accept+ and get
  #   the honest terminal response either way;
  # - HTTP 429 carrying Retry-After (the 2026 Wikimedia per-client API
  #   limits answer bursts this way) backs off min(Retry-After,
  #   RETRY_AFTER_CAP) seconds and retries ONCE per get; a second 429, a
  #   429 without the header, or an unreadable header is the honest error.
  module RedirectFollow
    # Statuses followed; any other status outside +accept+ is terminal.
    REDIRECT_STATUSES = [301, 302, 303, 307, 308].freeze
    # Hop cap — beyond this the chain is honestly a loop.
    MAX_REDIRECTS = 5
    # Too Many Requests — the one status that may earn a back-off.
    RATE_LIMITED = 429
    # Longest Retry-After pause honoured, in seconds: a larger ask is a
    # quota exhausted, not a burst — the retry after the cap then fails
    # honestly instead of stalling a sync for an hour.
    RETRY_AFTER_CAP = 120
    # The real pause; tests inject their own sleeper.
    SLEEPER = ->(seconds) { Kernel.sleep(seconds) }

    # == The bounded transient retry (opt-in: +tries:+)
    #
    # A gateway that answers 502/503/504 once, or a connection reset or
    # timed out mid-request, is a passing state of the server or the wire,
    # not an answer about the file: one such answer on a sidecar file cost
    # a whole source its sync (a 503 from a commit-pinned raw file that
    # answered 200 within the hour). A caller passing +tries:+ (the shared
    # single-file and zip fetchers pass TRANSIENT_TRIES) has such a request
    # asked again after a short wait, TRANSIENT_WAIT seconds doubling, at
    # most +tries+ asks in all; a short Retry-After on the 5xx is honoured
    # instead of the wait, a long one (over TRANSIENT_RETRY_AFTER_MAX)
    # stops at once — the server asked for longer than a sync waits. The
    # last failure raises the caller's error naming the tries. NEVER
    # retried: a refusal (401, 403, 429 keeps its own one back-off above),
    # an answer (404 and every other status), a challenge page whatever its
    # status, a refused connection. A refusal is never worked around. The
    # paced engine (Nabu::PacedCrawl) passes no +tries+ and keeps its own
    # rules for an item a server cannot serve.
    TRANSIENT_STATUSES = [502, 503, 504].freeze
    # How many asks in all a transient failure earns (the first included).
    TRANSIENT_TRIES = 3
    # The first wait between tries, in seconds; it doubles per try.
    TRANSIENT_WAIT = 3
    # The longest Retry-After a transient 5xx may ask for and still be
    # waited out, in seconds.
    TRANSIENT_RETRY_AFTER_MAX = 30
    # What a challenge page looks like: the CDN's own header, or the first
    # bytes of its body. Matched case-insensitively on the head only.
    CHALLENGE_HEADER = "cf-mitigated"
    CHALLENGE_BODY = /just a moment|challenge-platform|cf-chl|captcha|are you a robot|verify you are human/i
    CHALLENGE_HEAD_BYTES = 4096
    # Transport failures that are a dropped or stalled wire (retried), as
    # opposed to a refused connection or a name that does not resolve
    # (not retried: nothing is listening, and asking again changes nothing).
    TRANSIENT_TRANSPORT = /reset|timed? ?out|timeout|expired|end of file|EOFError|broken pipe|closed/i

    class << self
      # A process-wide stand-in for the pause when the caller passes no
      # +sleeper+ (tests set it around fetchers that do not expose one;
      # nil restores the real pause).
      attr_writer :sleeper

      def sleeper = @sleeper || SLEEPER
    end

    # A transport failure that asking again may mend.
    class TransientTransport < StandardError; end

    # A signed CDN URL's query must travel BYTE-VERBATIM (the aranese/HF
    # xet-bridge 403, 2026-08-20): Faraday's default params machinery
    # decode/encode-cycles the query — re-sorting params, normalizing
    # escapes (%7E → ~) — and CloudFront matches the requested URL against
    # the signed Policy's Resource string byte-for-byte, so any mangle is
    # a 403 on a URL that curls fine. This encoder satisfies Faraday's
    # decode→Hash / encode→String contract while smuggling the raw query
    # through untouched. Callers passing explicit params would land beside
    # the raw key — RedirectFollow never does (headers only).
    module VerbatimQuery
      RAW = "__nabu_raw_query__"

      def self.decode(query) = { RAW => query }

      def self.encode(params)
        raw = params[RAW]
        rest = params.except(RAW)
        return raw.to_s if rest.empty?

        [raw, Faraday::FlatParamsEncoder.encode(rest)].reject { |part| part.to_s.empty? }.join("&")
      end
    end

    # GET +url+ over the Faraday connection +http+, following redirects.
    # Returns [response, final_url] when the status lands in +accept+;
    # raises +error+ (the caller's error class) for any other non-redirect
    # status, a redirect without a Location, a chain past MAX_REDIRECTS, or
    # a transport failure.
    #
    # +stream+ (P41-2, the 5.9 GB OpenITI artifact): a factory called at the
    # START of every hop, returning that hop's Faraday on_data proc — the
    # response body then streams through the proc chunk by chunk instead of
    # buffering in memory. A factory (not a bare proc) because a redirect
    # hop's body streams too: the caller resets its sink each hop, so only
    # the terminal artifact's bytes survive.
    #
    # +sleeper+ takes the Retry-After pause in seconds (tests inject one).
    # +tries+: the bounded transient retry (see TRANSIENT_STATUSES); 1, the
    # default, asks once as before.
    def self.get(url, http:, error:, headers: {}, accept: [200], stream: nil, sleeper: nil, tries: 1)
      sleeper ||= self.sleeper
      current = url
      hops = 0
      backed_off = false
      failed = 0 # transient failures so far (each one a try spent)
      loop do
        response = begin
          attempt(current, http: http, error: error, headers: headers, on_data: stream&.call,
                           transient: tries > 1)
        rescue TransientTransport => e
          failed += 1
          raise error, "transport error for #{current}: #{e.message} (#{tries_words(failed)})" if failed >= tries

          sleeper.call(transient_wait(failed))
          next
        end
        return [response, current] if accept.include?(response.status)

        if response.status == RATE_LIMITED && !backed_off && (pause = retry_after(response))
          backed_off = true
          sleeper.call(pause)
          next
        end
        if tries > 1 && TRANSIENT_STATUSES.include?(response.status)
          failed += 1
          sleeper.call(transient_pause(response, current, tried: failed, tries: tries, error: error))
          next
        end
        raise error, "HTTP #{response.status} for #{current}" unless REDIRECT_STATUSES.include?(response.status)

        hops += 1
        raise error, "too many redirects (more than #{MAX_REDIRECTS} hops) for #{url}" if hops > MAX_REDIRECTS

        location = response.headers["location"].to_s
        raise error, "HTTP #{response.status} redirect without a Location header for #{current}" if location.empty?

        current = URI.join(current, location).to_s
      end
    end

    # The capped pause a 429's Retry-After asks for (delta-seconds or an
    # HTTP-date), or nil when the header is absent or unreadable.
    def self.retry_after(response)
      value = response.headers["retry-after"].to_s.strip
      seconds = if value.match?(/\A\d+\z/)
                  value.to_i
                else
                  (Time.httpdate(value) - Time.now).ceil
                end
      seconds.clamp(0, RETRY_AFTER_CAP)
    rescue ArgumentError
      nil
    end
    private_class_method :retry_after

    # The wait before the next try of a transient 5xx, or the caller's
    # error when there is no next try: the tries are spent, the answer is
    # a challenge page, or its Retry-After asks for longer than a sync
    # waits.
    def self.transient_pause(response, url, tried:, tries:, error:)
      raise error, "HTTP #{response.status} for #{url} — a challenge page, not retried" if challenge?(response)
      raise error, "HTTP #{response.status} for #{url} (#{tries_words(tried)})" if tried >= tries

      asked = response.headers["retry-after"].to_s.strip.empty? ? nil : retry_after(response)
      return transient_wait(tried) if asked.nil?
      return asked if asked <= TRANSIENT_RETRY_AFTER_MAX

      raise error, "HTTP #{response.status} for #{url} — Retry-After asks #{response.headers['retry-after']}, " \
                   "longer than a sync waits (#{tries_words(tried)})"
    end
    private_class_method :transient_pause

    def self.transient_wait(tried) = TRANSIENT_WAIT * (2**(tried - 1))
    private_class_method :transient_wait

    def self.tries_words(tried) = tried == 1 ? "1 try" : "#{tried} tries"
    private_class_method :tries_words

    def self.challenge?(response)
      return true if response.headers[CHALLENGE_HEADER].to_s.match?(/challenge/i)

      head = response.body.to_s.byteslice(0, CHALLENGE_HEAD_BYTES).to_s.dup.force_encoding(Encoding::BINARY)
      head.match?(Regexp.new(CHALLENGE_BODY.source.b, CHALLENGE_BODY.options))
    end
    private_class_method :challenge?

    def self.attempt(url, http:, error:, headers:, on_data: nil, transient: false)
      # The encoder must be in place BEFORE the url is assigned — Request#url
      # decodes the query with options.params_encoder at assignment time, so
      # `http.get(url) { … }` would already have mangled it.
      http.get do |request|
        request.options.params_encoder = VerbatimQuery
        request.url(url)
        request.headers.update(headers)
        request.options.on_data = on_data unless on_data.nil?
      end
    rescue Faraday::TimeoutError => e
      raise TransientTransport, e.message if transient

      raise error, "transport error for #{url}: #{e.message}"
    rescue Faraday::Error => e
      raise TransientTransport, e.message if transient && transient_transport?(e)

      raise error, "transport error for #{url}: #{e.message}"
    end
    private_class_method :attempt

    # A dropped or stalled wire (reset, timeout, early end of stream), by
    # the wrapped exception's class or the message's words; a refused
    # connection or an unresolvable name is not one.
    def self.transient_transport?(error)
      return false if error.message.match?(/refused|getaddrinfo|name or service|nodename/i)

      wrapped = error.respond_to?(:wrapped_exception) ? error.wrapped_exception : nil
      return true if wrapped.is_a?(Errno::ECONNRESET) || wrapped.is_a?(Errno::EPIPE) || wrapped.is_a?(EOFError)

      error.message.match?(TRANSIENT_TRANSPORT)
    end
    private_class_method :transient_transport?
  end
end
