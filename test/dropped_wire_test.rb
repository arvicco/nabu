# frozen_string_literal: true

require_relative "test_helper"
require "openssl"

# The one rule for "a dropped or stalled wire" (Nabu::DroppedWire): the
# transport failures asking again may mend, in every wording Ruby, OpenSSL
# and Faraday give them, and never a refused connection, an unresolvable
# name, a certificate that fails verification or an HTTP answer.
class DroppedWireTest < Minitest::Test
  URL = "https://example.org/api/fragments/retrieve-all?skip=1000"

  DROPPED = [
    "SSL_read: unexpected eof while reading",
    "end of file reached",
    "EOFError",
    "Connection reset by peer",
    "Connection reset by peer - SSL_connect",
    "Broken pipe",
    "stream closed in another thread",
    "Net::ReadTimeout with #<TCPSocket:(closed)>",
    "Net::OpenTimeout",
    "execution expired",
    "timeout",
    "Failed to open TCP connection to example.org:443 (execution expired)",
    "SSL_read: sslv3 alert bad record mac",
    "EOF occurred in violation of protocol"
  ].freeze

  NOT_DROPPED = [
    "Failed to open TCP connection to example.org:443 (Connection refused - connect(2) for \"example.org\" port 443)",
    "Failed to open TCP connection to nowhere.invalid:443 (getaddrinfo: nodename nor servname provided, or not known)",
    "Temporary failure in name resolution",
    "SSL_connect returned=1 errno=0 peeraddr=1.2.3.4:443 state=error: certificate verify failed " \
    "(unable to get local issuer certificate)",
    "SSL_connect returned=1 errno=0 state=error: certificate verify failed (certificate has expired)",
    "boom"
  ].freeze

  def test_every_wording_of_a_dropped_wire_matches
    DROPPED.each { |text| assert Nabu::DroppedWire.text?(text), text }
  end

  def test_a_refusal_a_missing_name_a_bad_certificate_never_match
    NOT_DROPPED.each { |text| refute Nabu::DroppedWire.text?(text), text }
  end

  def test_a_fetch_error_is_read_after_its_url_only
    assert dropped?("transport error for #{URL}: SSL_read: unexpected eof while reading")
    assert dropped?("riig record crawl: transport error for #{URL}: Connection reset by peer")
    assert dropped?("transport error for #{URL}: execution expired (3 tries)")
    refute dropped?("transport error for https://x.org/timeout-eof: boom"), "the url's own words are not the failure"
    refute dropped?("HTTP 504 for #{URL}"), "an HTTP answer is no dropped wire"
    refute dropped?("transport error for #{URL}: #{NOT_DROPPED[3]}")
  end

  def dropped?(message) = Nabu::DroppedWire.fetch_error?(Nabu::FetchError.new(message))

  def test_a_wrapped_exception_is_read_by_its_class
    reset = Faraday::ConnectionFailed.new(Errno::ECONNRESET.new)
    assert Nabu::DroppedWire.error?(reset)
    eof = Faraday::SSLError.new(OpenSSL::SSL::SSLError.new("SSL_read: unexpected eof while reading"))
    assert Nabu::DroppedWire.error?(eof)
    cert = Faraday::SSLError.new(OpenSSL::SSL::SSLError.new(NOT_DROPPED[3]))
    refute Nabu::DroppedWire.error?(cert)
    refute Nabu::DroppedWire.error?(Faraday::ConnectionFailed.new(Errno::ECONNREFUSED.new))
  end

  def test_the_paced_engine_maps_a_dropped_wire_to_the_timeout_outcome
    error = Nabu::FetchError.new("transport error for #{URL}: SSL_read: unexpected eof while reading")
    assert Nabu::PacedCrawl.dropped_wire?(error)
    outcome = Nabu::PacedCrawl.timeout_outcome(error)
    assert_equal :timeout, outcome.status
    assert_match(/\Atransport error for /, outcome.evidence[:body_head])

    cert = Nabu::FetchError.new("transport error for #{URL}: #{NOT_DROPPED[3]}")
    raised = assert_raises(Nabu::FetchError) { Nabu::PacedCrawl.timeout_outcome(cert) }
    assert_same cert, raised, "anything else stops the read, unchanged"
  end
end
