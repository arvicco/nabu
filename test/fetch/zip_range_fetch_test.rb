# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# Nabu::ZipRangeFetch: selected members of a remote zip, read by HTTP Range
# requests — the tail, the central directory, then each kept member's
# bytes — so the archive's excluded bulk is never transferred. Served by a
# WebMock stub that honours Range over a REAL repacked archive
# (test/fixtures/baley-manuscripts/fetch/jinteng-subset.zip: eleven real
# members of the Jinteng deposit, repacked with zip(1)); never the network.
class ZipRangeFetchTest < Minitest::Test
  ZIP = File.binread(File.join(Nabu::TestSupport.fixtures("baley-manuscripts"), "fetch", "jinteng-subset.zip"))
  URL = "https://zenodo.org/api/records/23870159/files/jinteng-alignment-dataset-1.0.0.zip/content"
  KEEP = ->(name) { (name.start_with?("dataset/") && !name.end_with?("strip_mapping.json")) || name == "LICENSE.md" }

  def setup
    @ranges = []
  end

  def stub_ranged(body = ZIP)
    stub_request(:get, URL).to_return do |request|
      range = request.headers["Range"].to_s
      first, last = range[/bytes=(\d+-\d+)/, 1].split("-").map(&:to_i)
      @ranges << [first, last]
      last = [last, body.bytesize - 1].min
      { status: 206, body: body.byteslice(first..last),
        headers: { "Content-Range" => "bytes #{first}-#{last}/#{body.bytesize}" } }
    end
  end

  def sync(dir, **)
    Nabu::ZipRangeFetch.sync!(url: URL, dir: dir, attic_dir: File.join(dir, ".attic"), select: KEEP, **)
  end

  def test_lands_only_the_selected_members_with_the_top_directory_stripped
    stub_ranged
    Dir.mktmpdir do |dir|
      result = sync(dir)
      landed = Dir.glob("**/*", base: dir).select { |rel| File.file?(File.join(dir, rel)) }.sort
      assert_equal %w[LICENSE.md dataset/alignment.json dataset/manifest.json dataset/shangshu/transcription.json
                      dataset/tsinghua/source_mapping.json dataset/tsinghua/transcription.json], landed
      assert_equal 6, result.kept
      assert_equal 5, result.skipped, "README, QUICKSTART, strip_mapping, RIGHTS, tools/build_media.py"
      refute result.not_modified
      expected = ZIP.bytesize
      assert_equal expected, result.size
      tsinghua = JSON.parse(File.read(File.join(dir, "dataset/tsinghua/transcription.json")))
      assert_equal "tsinghua", tsinghua["witness_id"]
    end
  end

  def test_never_reads_an_excluded_members_bytes
    stub_ranged
    Dir.mktmpdir do |dir|
      sync(dir)
      entries = Nabu::ZipReader.new(ZIP).entries.reject { |entry| entry.name.end_with?("/") }
      excluded = entries.reject { |entry| KEEP.call(entry.name.sub(%r{\A[^/]+/}, "")) }
      excluded.each do |entry|
        data_start = entry.local_header_offset + 30
        refute(@ranges.any? { |first, last| first <= data_start + 1 && last >= data_start + entry.compressed_size - 1 },
               "#{entry.name}'s bytes were requested")
      end
    end
  end

  def test_an_unchanged_archive_is_not_modified
    stub_ranged
    Dir.mktmpdir do |dir|
      first = sync(dir)
      requests = @ranges.size
      second = sync(dir)
      assert second.not_modified
      assert_equal first.sha, second.sha
      assert_operator @ranges.size - requests, :<=, 3, "a re-sync reads only the size probe, tail and directory"
    end
  end

  def test_a_member_dropped_upstream_is_atticked_after_the_guard
    stub_ranged
    Dir.mktmpdir do |dir|
      sync(dir)
      FileUtils.mkdir_p(File.join(dir, "dataset/gone"))
      File.write(File.join(dir, "dataset/gone/transcription.json"), "{}")
      File.write(File.join(dir, Nabu::ZipRangeFetch::STATE_FILE), "{}")
      seen = nil
      result = sync(dir, guard: ->(doomed) { seen = doomed })
      assert_equal [File.join(dir, "dataset/gone/transcription.json")], seen
      assert_equal ["dataset/gone/transcription.json"], result.atticked
      assert File.file?(File.join(dir, ".attic/dataset/gone/transcription.json"))
    end
  end

  def test_a_server_ignoring_range_is_refused
    stub_request(:get, URL).to_return(status: 200, body: "x")
    Dir.mktmpdir do |dir|
      error = assert_raises(Nabu::ZipRangeFetch::Error) { sync(dir) }
      assert_match(/Range/, error.message)
    end
  end

  def test_each_kept_member_is_one_request
    stub_ranged
    Dir.mktmpdir do |dir|
      result = sync(dir)
      assert_equal 3 + result.kept, @ranges.size, "size probe, tail, directory, then one read per member"
    end
  end

  # Coalescing (opt-in): kept members that lie back to back in the archive
  # are read with ONE Range request per run — LICENSE.md alone (build_media.py
  # follows it, excluded), then the five dataset members in a row — and an
  # excluded member's bytes are still never requested.
  def test_coalescing_reads_each_run_of_adjacent_kept_members_in_one_request
    stub_ranged
    Dir.mktmpdir do |dir|
      result = sync(dir, coalesce: true)
      assert_equal 6, result.kept
      assert_equal 3 + 2, @ranges.size, "size probe, tail, directory, then one read per run of adjacent members"
      tsinghua = JSON.parse(File.read(File.join(dir, "dataset/tsinghua/transcription.json")))
      assert_equal "tsinghua", tsinghua["witness_id"]
      entries = Nabu::ZipReader.new(ZIP).entries.reject { |entry| entry.name.end_with?("/") }
      entries.reject { |entry| KEEP.call(entry.name.sub(%r{\A[^/]+/}, "")) }.each do |entry|
        data_start = entry.local_header_offset + 30
        refute(@ranges.any? { |first, last| first <= data_start + 1 && last >= data_start + entry.compressed_size - 1 },
               "#{entry.name}'s bytes were requested")
      end
    end
  end

  def test_a_coalesced_run_is_cut_at_the_byte_cap
    stub_ranged
    Dir.mktmpdir do |dir|
      result = sync(dir, coalesce: true, coalesce_max_bytes: 1)
      assert_equal 3 + result.kept, @ranges.size, "a cap below any member reads one member per request"
    end
  end

  # Pacing (opt-in): a host that answers bursts as unusual traffic gets at
  # least pace_seconds between the starts of two requests.
  def test_pacing_spaces_every_request_after_the_first
    stub_ranged
    pauses = []
    now = 100.0
    Dir.mktmpdir do |dir|
      sync(dir, pace_seconds: 10, sleeper: ->(seconds) { pauses << seconds }, clock: -> { now += 1 })
    end
    assert_equal @ranges.size - 1, pauses.size, "every request but the first waits"
    assert(pauses.all? { |seconds| seconds.positive? && seconds <= 10 })
  end

  def test_no_pacing_by_default
    stub_ranged
    pauses = []
    Dir.mktmpdir { |dir| sync(dir, sleeper: ->(seconds) { pauses << seconds }) }
    assert_empty pauses
  end

  def test_progress_names_the_members_read_so_far
    stub_ranged
    lines = []
    Dir.mktmpdir do |dir|
      sync(dir, progress: ->(line) { lines << line }, progress_every: 2)
    end
    member_lines = lines.grep(/members read/)
    assert_equal(["2/6", "4/6", "6/6"], member_lines.map { |line| line[%r{\d+/\d+}] })
    assert(member_lines.all? { |line| line.end_with?("\n") }, "whole lines, so a detached run's log shows them")
  end

  def test_the_connection_carries_bounded_timeouts
    options = Nabu::ZipRangeFetch.default_http.options
    assert_equal Nabu::ZipRangeFetch::OPEN_TIMEOUT, options.open_timeout
    assert_equal Nabu::ZipRangeFetch::READ_TIMEOUT, options.read_timeout
  end

  def test_a_stalled_read_fails_naming_the_url_and_the_byte_range_after_bounded_retries
    stub_request(:get, URL).to_timeout
    pauses = []
    Dir.mktmpdir do |dir|
      error = assert_raises(Nabu::ZipRangeFetch::Error) { sync(dir, sleeper: ->(seconds) { pauses << seconds }) }
      assert_includes error.message, URL
      assert_includes error.message, "bytes=0-0"
      assert_match(/after #{Nabu::ZipRangeFetch::ATTEMPTS} attempts/, error.message)
    end
    assert_equal Nabu::ZipRangeFetch::ATTEMPTS - 1, pauses.size
    assert_requested :get, URL, times: Nabu::ZipRangeFetch::ATTEMPTS
  end

  def test_a_passing_server_error_is_retried
    calls = 0
    stub_request(:get, URL).to_return do |request|
      calls += 1
      next { status: 503, body: "busy" } if calls == 2

      first, last = request.headers["Range"][/bytes=(\d+-\d+)/, 1].split("-").map(&:to_i)
      last = [last, ZIP.bytesize - 1].min
      { status: 206, body: ZIP.byteslice(first..last),
        headers: { "Content-Range" => "bytes #{first}-#{last}/#{ZIP.bytesize}" } }
    end
    pauses = []
    Dir.mktmpdir do |dir|
      assert_equal 6, sync(dir, sleeper: ->(seconds) { pauses << seconds }).kept
    end
    assert_equal 1, pauses.size
  end

  def test_a_client_error_is_not_retried
    stub_request(:get, URL).to_return(status: 404, body: "gone")
    pauses = []
    Dir.mktmpdir do |dir|
      error = assert_raises(Nabu::ZipRangeFetch::Error) { sync(dir, sleeper: ->(seconds) { pauses << seconds }) }
      assert_includes error.message, "404"
    end
    assert_empty pauses
  end

  # The repository's file API answers every Range request with a redirect
  # to a short-lived signed storage URL; the signed URL is reused while it
  # is fresh, so each member costs one round trip, not two.
  MIRROR = "https://storage.example.org/bucket/data?X-Amz-Expires=60&X-Amz-Signature=abc"

  def stub_redirecting(mirror_refuses: [])
    stub_request(:get, URL).to_return(status: 302, headers: { "Location" => MIRROR })
    mirror_calls = 0
    stub_request(:get, MIRROR).to_return do |request|
      mirror_calls += 1
      next { status: 403, body: "Request has expired" } if mirror_refuses.include?(mirror_calls)

      first, last = request.headers["Range"][/bytes=(\d+-\d+)/, 1].split("-").map(&:to_i)
      last = [last, ZIP.bytesize - 1].min
      { status: 206, body: ZIP.byteslice(first..last),
        headers: { "Content-Range" => "bytes #{first}-#{last}/#{ZIP.bytesize}" } }
    end
  end

  def test_a_fresh_signed_redirect_is_reused
    stub_redirecting
    Dir.mktmpdir do |dir|
      assert_equal 6, sync(dir).kept
    end
    assert_requested :get, URL, times: 1
    assert_requested :get, MIRROR, times: 9
  end

  def test_a_stale_signed_redirect_is_resolved_again
    stub_redirecting
    now = 0.0
    clock = -> { now += Nabu::ZipRangeFetch::REDIRECT_REUSE_SECONDS }
    Dir.mktmpdir do |dir|
      sync(dir, clock: clock)
    end
    assert_requested :get, URL, times: 9
  end

  def test_a_refused_signed_redirect_falls_back_to_the_original_url
    stub_redirecting(mirror_refuses: [3])
    pauses = []
    Dir.mktmpdir do |dir|
      assert_equal 6, sync(dir, sleeper: ->(seconds) { pauses << seconds }).kept
    end
    assert_requested :get, URL, times: 2
    assert_empty pauses, "an expired signature is re-resolved at once, not backed off"
  end

  def test_a_corrupt_member_fails_its_crc
    corrupt = ZIP.dup
    entry = Nabu::ZipReader.new(ZIP).entries.find { |e| e.name.end_with?("LICENSE.md") }
    name_length, extra_length = corrupt.byteslice(entry.local_header_offset + 26, 4).unpack("vv")
    at = entry.local_header_offset + 30 + name_length + extra_length
    corrupt.setbyte(at, corrupt.getbyte(at) ^ 0xFF)
    stub_ranged(corrupt)
    Dir.mktmpdir do |dir|
      assert_raises(Nabu::ZipRangeFetch::Error) { sync(dir) }
      refute File.exist?(File.join(dir, "LICENSE.md")), "nothing lands when one member fails"
    end
  end
end
