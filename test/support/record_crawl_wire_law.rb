# frozen_string_literal: true

# THE WIRE LAW for the record crawls outside the paced engine (riig,
# ig_cyprus, oracc's translation fragments, ctilc): whether one record's
# request is asked again is decided by the one shared rule, Nabu::DroppedWire,
# through the shared bounded retry (Nabu::RedirectFollow, TRANSIENT_TRIES
# asks in all). A dropped wire — in both wordings the field gave
# ("SSL_read: unexpected eof while reading", "Connection reset by peer") —
# is asked again and the record lands; a certificate that fails
# verification is a refusal of trust and stops at once, asked once.
#
# Hooks (the including test's own):
#   wire_law_url  -> the one record url the request goes to
#   wire_law_body -> a body the adapter accepts as that record
#   wire_law_get  -> performs the adapter's own record request, returning
#                    the body it would persist (raises Nabu::FetchError)
module RecordCrawlWireLaw
  WIRE_LAW_DROPS = {
    "SSL_read: unexpected eof while reading" =>
      -> { Faraday::SSLError.new(OpenSSL::SSL::SSLError.new("SSL_read: unexpected eof while reading")) },
    "Connection reset by peer" => -> { Faraday::ConnectionFailed.new("Connection reset by peer") }
  }.freeze
  WIRE_LAW_CERT = "SSL_connect returned=1 errno=0 state=error: certificate verify failed " \
                  "(unable to get local issuer certificate)"

  def test_wire_law_a_dropped_wire_is_asked_again_and_the_record_lands
    WIRE_LAW_DROPS.each do |words, drop|
      WebMock.reset!
      stub_request(:get, wire_law_url).to_raise(drop.call).then
                                      .to_return(status: 200, body: wire_law_body)
      assert_equal wire_law_body, wire_law_get, "#{words}: asked again, the record lands"
      assert_requested :get, wire_law_url, times: 2
    end
  end

  def test_wire_law_a_wire_that_keeps_dropping_stops_after_the_bounded_tries
    stub_request(:get, wire_law_url).to_raise(WIRE_LAW_DROPS.values.last.call)
    error = assert_raises(Nabu::FetchError) { wire_law_get }
    assert_match(/transport error for .*Connection reset by peer \(#{Nabu::RedirectFollow::TRANSIENT_TRIES} tries\)/,
                 error.message)
    assert_requested :get, wire_law_url, times: Nabu::RedirectFollow::TRANSIENT_TRIES
  end

  def test_wire_law_a_certificate_failure_stops_at_once
    stub_request(:get, wire_law_url).to_raise(Faraday::SSLError.new(WIRE_LAW_CERT))
    error = assert_raises(Nabu::FetchError) { wire_law_get }
    assert_match(/transport error for .*certificate verify failed/, error.message)
    assert_requested :get, wire_law_url, times: 1
  end
end
