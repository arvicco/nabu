# frozen_string_literal: true

require "openssl"
require "tmpdir"

# THE DROPPED-WIRE LAW (Nabu::DroppedWire), proved through each paced lane's
# REAL wiring: a connection cut mid-answer — a TLS stream that ends early
# ("SSL_read: unexpected eof while reading"), a reset — is a dropped answer,
# not an answer about the item. The lane maps it to the :timeout outcome,
# the engine asks again (its doubling timeout backoff), and the read goes
# on; a certificate that fails verification is no dropped wire and stops
# the read.
#
# PacedCrawlConformance and PacedCrawlUnservedWiring include this module,
# so every paced lane runs it through the hooks it already defines
# (paced_crawl_engine, pcu_ids). An id the script answers :unserved goes
# through the lane's real fetch_one; while the law drops the wire, every
# request the lane makes raises the given transport failure (a WebMock stub
# laid over the lane's own, removed afterwards). A test whose lane has no
# transport (the engine's own fakes) overrides #pcd_with_dropped_wire.
module PacedCrawlDroppedWireLaw
  PCD_EOF = "SSL_read: unexpected eof while reading"
  PCD_CERT = "SSL_connect returned=1 errno=0 peeraddr=192.0.2.1:443 state=error: " \
             "certificate verify failed (unable to get local issuer certificate)"

  # Run the block with every request raising +error+.
  def pcd_with_dropped_wire(error)
    stub = stub_request(:any, /./).to_raise(error)
    yield
  ensure
    WebMock::StubRegistry.instance.remove_request_stub(stub) if stub
  end

  # An engine over +dir+ whose +target+ id meets +drops+ failures of
  # +error+ before upstream answers it; returns [engine, asked ids].
  def pcd_engine(dir, target:, error:, drops:)
    asked = []
    dropping = false
    left = drops
    engine = paced_crawl_engine(dir: dir, ids: pcu_ids, slice: pcu_ids.size,
                                script: ->(_id) { dropping ? :unserved : :ok })
    wired = engine.rewire(fetch_one: lambda do |id, original|
      asked << id
      next original.call(id) unless id == target && left.positive?

      left -= 1
      dropping = true
      begin
        pcd_with_dropped_wire(error) { original.call(id) }
      ensure
        dropping = false
      end
    end)
    [wired, asked]
  end

  def pcd_assert_retried(error)
    Dir.mktmpdir do |dir|
      target = pcu_ids[2]
      engine, asked = pcd_engine(dir, target: target, error: error, drops: 1)
      report = engine.slice!
      assert_equal 2, asked.count(target), "the dropped answer is asked again"
      assert_equal pcu_ids.size, report.ok, "the read went on to the end of the cone"
      assert_equal :yield, report.classification
      assert(engine.ledger.values.flatten.none?(target), "a dropped answer is no verdict on the item")
      assert_empty engine.unserved, "nor an item the server cannot serve"
    end
  end

  def test_dropped_wire_law_a_tls_stream_cut_short_is_asked_again
    pcd_assert_retried(OpenSSL::SSL::SSLError.new(PCD_EOF))
  end

  def test_dropped_wire_law_a_reset_connection_is_asked_again
    pcd_assert_retried(Errno::ECONNRESET.new)
  end

  def test_dropped_wire_law_a_certificate_that_fails_verification_stops_the_read
    Dir.mktmpdir do |dir|
      engine, = pcd_engine(dir, target: pcu_ids[2], error: OpenSSL::SSL::SSLError.new(PCD_CERT), drops: 1_000)
      error = assert_raises(Nabu::Error) { engine.slice! }
      assert_match(/certificate verify failed/, error.message)
    end
  end
end
