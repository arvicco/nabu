# frozen_string_literal: true

module Nabu
  # The ONE rule for "a dropped or stalled wire": a transport failure that
  # is no answer about what was asked, so asking again may mend it — a
  # timeout, a reset connection, a broken pipe, a stream that ended early
  # (in every wording Ruby, OpenSSL and Faraday give it: "end of file
  # reached", EOFError, "SSL_read: unexpected eof while reading", "stream
  # closed"…). Never one: a refused connection or a name that does not
  # resolve (nothing is listening; asking again changes nothing), a
  # certificate that fails verification (a refusal of trust, never worked
  # around) or an HTTP status (an answer).
  #
  # Read by RedirectFollow's opt-in bounded retry (on the Faraday error it
  # catches) and by every paced reader through Nabu::PacedCrawl (on the
  # "transport error for <url>: <failure>" message RedirectFollow raises),
  # where a dropped wire is the :timeout outcome the engine retries with its
  # doubling backoff. Requires nothing, so both load it without a cycle.
  module DroppedWire
    # The words of a dropped or stalled wire.
    WORDS = /
      timeout | timed\s?out | execution\s+expired |
      end\s+of\s+file | EOFError | \beof\b | SSL_read |
      connection\s+reset | reset\s+by\s+peer | ECONNRESET |
      broken\s+pipe | EPIPE |
      stream\s+closed | closed\s+stream | connection\s+closed | closed\s+by\s+(?:the\s+)?remote
    /xi
    # The words that make a failure something else, whatever else it says.
    NEVER = /
      refused | getaddrinfo | nodename | name\s+or\s+service | name\s+resolution |
      no\s+address\s+associated | network\s+is\s+unreachable | no\s+route\s+to\s+host |
      certificate | verify\s+failed | \bunknown\s+ca\b
    /xi
    # RedirectFollow's message for a transport failure, wherever a caller's
    # message wraps it: the failure is what follows the url.
    TRANSPORT_FAILURE = /transport error for (?:HEAD )?\S+: (.*)/m
    # The socket's own exceptions for a reset, a broken pipe, an early end.
    DROPPED_CLASSES = [Errno::ECONNRESET, Errno::EPIPE, EOFError].freeze

    # Is +text+ (a failure's own words) a dropped or stalled wire?
    def self.text?(text)
      text = text.to_s
      !text.match?(NEVER) && text.match?(WORDS)
    end

    # Is +error+ (a transport exception, e.g. a Faraday error wrapping the
    # socket's own) a dropped or stalled wire, by the wrapped exception's
    # class or by its words?
    def self.error?(error)
      return false if error.message.to_s.match?(NEVER)

      wrapped = error.respond_to?(:wrapped_exception) ? error.wrapped_exception : nil
      return true if [error, wrapped].any? { |e| DROPPED_CLASSES.any? { |klass| e.is_a?(klass) } }

      text?(error.message) || (!wrapped.nil? && text?(wrapped.message))
    end

    # Is +error+ (a fetch error whose message carries RedirectFollow's
    # "transport error for <url>: <failure>") a dropped or stalled wire?
    # Only the failure's words are read, never the url's.
    def self.fetch_error?(error)
      failure = error.message.to_s[TRANSPORT_FAILURE, 1]
      !failure.nil? && text?(failure)
    end
  end
end
