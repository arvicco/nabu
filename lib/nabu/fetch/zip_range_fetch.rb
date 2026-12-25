# frozen_string_literal: true

require "digest"
require "fileutils"
require "json"
require "time"
require "zlib"

require_relative "../redirect_follow"
require_relative "zip_fetch"
require_relative "git_fetch"

module Nabu
  # SELECTED members of a remote zip, read with HTTP Range requests (P153;
  # first consumer the Baley excavated-manuscript alignment deposits on
  # Zenodo, whose 38–570 MB zips are ~99% manuscript-image crops beside a
  # few MB of JSON). The archive is read the honest way, tail inward
  # (Nabu::ZipReader's doctrine): the End-Of-Central-Directory record, then
  # the central directory, then — per kept member — its local header and
  # exactly its compressed bytes. An excluded member's bytes are never
  # requested.
  #
  # == Contract
  #
  #   prepare!   size probe (bytes=0-0 → Content-Range), EOCD, directory;
  #              the directory's sha256 is the archive identity — equal to
  #              the stored pin with every kept file on disk = not modified.
  #              Otherwise every kept member is fetched, inflated and CRC-32
  #              checked IN MEMORY; doomed = live files not kept any more.
  #   [guard]    the caller's breaker.
  #   complete!  attic the doomed (GitFetch manifest shape), write the kept
  #              members (tmp+rename), delete the doomed, write the state.
  #
  # Member names lose the archive's single top directory when there is one
  # (the ZipFetch layout rule). Zip64, encrypted members and methods other
  # than stored/deflate raise Error, as does a server answering a Range
  # request with anything but 206 (no silent whole-archive download).
  #
  # == Cost and bounds (the INEL Enets first sync, 2026-12-23)
  #
  # Every request is a fresh TLS connection; a repository that redirects
  # each request to a signed storage URL (fdr.uni-hamburg.de → its S3, 60 s
  # signatures) doubles that — ~1.25 s per read was measured, so 679
  # members read as header + data (two reads each) ran 28 minutes with no
  # line printed and nothing on disk, and were taken for a hang. Hence:
  # one read per member (the span up to the next member's local header,
  # which holds header, name, extra and data exactly); the signed redirect
  # target reused while fresh (REDIRECT_REUSE_SECONDS, well inside the
  # signature's life; a refusal re-resolves through the original URL at
  # once); a progress line every +progress_every+ members; explicit
  # connect/read timeouts on the connection; and a bounded retry of a
  # transport failure or 5xx, after which Error names the URL and the byte
  # range.
  #
  # == Coalescing (opt-in, coalesce: true)
  #
  # A deposit whose kept members lie back to back (the e-NDP registers' 512
  # PAGE files at the end of a 914 MB zip) is read one Range request per
  # RUN of adjacent kept members instead of one per member: a run grows
  # while the next kept member's local header begins exactly where the
  # previous member's span ends (so no excluded byte is ever requested)
  # and while the run's span stays within coalesce_max_bytes.
  #
  # == Pacing (opt-in, pace_seconds:)
  #
  # A host that answers a burst of requests as unusual traffic (Zenodo)
  # gets at least pace_seconds between the starts of two reads.
  class ZipRangeFetch
    class Error < Nabu::Error; end

    # A transport failure or server error — retried, ATTEMPTS bounded.
    class Transient < Error; end

    STATE_FILE = ".zip-range-fetch.json"

    # Seconds to open a connection (DNS, TCP, TLS) and to wait on one read.
    OPEN_TIMEOUT = 30
    READ_TIMEOUT = 60
    # Tries per Range read; the pause before try n is BACKOFF_SECONDS * (n - 1).
    ATTEMPTS = 3
    BACKOFF_SECONDS = 5
    # How long a redirect's target (a signed storage URL) is reused.
    REDIRECT_REUSE_SECONDS = 30
    # A progress line every this many members.
    PROGRESS_EVERY = 25
    # The most bytes one coalesced Range read may span.
    COALESCE_MAX_BYTES = 32 * 1024 * 1024
    # Statuses handed back by RedirectFollow rather than raised there (429
    # stays with RedirectFollow's Retry-After back-off).
    ANSWERED = ([200, 206] + (400..599).to_a - [429]).freeze
    SLEEPER = ->(seconds) { Kernel.sleep(seconds) }
    CLOCK = -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }

    # const: the EOCD record's fixed size (ZIP format), not a corpus count
    EOCD_BYTES = 22
    # const: the EOCD record + the 64 KiB comment cap (ZIP format), not a corpus count
    TAIL_BYTES = EOCD_BYTES + 0xFFFF
    # const: ZIP format signatures and sentinels, not a corpus claim
    EOCD_SIGNATURE = "PK\x05\x06".b
    CENTRAL_SIGNATURE = "PK\x01\x02".b
    LOCAL_SIGNATURE = "PK\x03\x04".b
    ZIP64_32 = 0xFFFFFFFF
    METHODS = { 0 => :stored, 8 => :deflate }.freeze

    Entry = Data.define(:name, :compression, :flags, :crc32, :compressed_size, :uncompressed_size,
                        :local_header_offset)
    Result = Data.define(:sha, :size, :kept, :skipped, :atticked, :not_modified)

    def self.sync!(url:, dir:, attic_dir:, select:, guard: nil, **)
      fetch = new(url: url, dir: dir, attic_dir: attic_dir, select: select, **)
      fetch.prepare!
      guard&.call(fetch.doomed_paths) unless fetch.not_modified?
      fetch.complete!
      fetch.result
    end

    # The connection: ZipFetch's certificate store, with bounded timeouts.
    def self.default_http
      @default_http ||= Faraday.new(ssl: { verify: true, cert_store: ZipFetch.extra_cert_store },
                                    request: { open_timeout: OPEN_TIMEOUT, read_timeout: READ_TIMEOUT,
                                               write_timeout: READ_TIMEOUT })
    end

    def initialize(url:, dir:, attic_dir:, select:, http: self.class.default_http, progress: nil,
                   progress_every: PROGRESS_EVERY, sleeper: SLEEPER, clock: CLOCK,
                   coalesce: false, coalesce_max_bytes: COALESCE_MAX_BYTES, pace_seconds: 0)
      @url = url
      @dir = dir
      @attic_dir = attic_dir
      @select = select
      @http = http
      @progress = progress
      @progress_every = progress_every
      @sleeper = sleeper
      @clock = clock
      @coalesce = coalesce
      @coalesce_max_bytes = coalesce_max_bytes
      @pace_seconds = pace_seconds
      @last_request_at = nil
      @resolved = nil
      @kept = {}
      @doomed = []
      @atticked = []
      @skipped = 0
      @not_modified = false
    end

    def not_modified? = @not_modified

    def doomed_paths = @doomed.map { |rel| File.join(@dir, rel) }

    def result
      Result.new(sha: @sha, size: @size, kept: @kept_count, skipped: @skipped, atticked: @atticked,
                 not_modified: @not_modified)
    end

    def prepare!
      @size = archive_size
      entries = read_directory
      top = single_top(entries)
      files = entries.reject { |entry| entry.name.end_with?("/") }
      chosen = files.filter_map do |entry|
        rel = top ? entry.name.delete_prefix(top) : entry.name
        @select.call(rel) ? [rel, entry] : nil
      end
      @skipped = files.size - chosen.size
      @kept_count = chosen.size
      if unchanged?(chosen.map(&:first))
        @not_modified = true
        return
      end

      @progress&.call("#{@url}: #{chosen.size} of #{files.size} members by Range…\n")
      read_members(chosen, spans(entries))
      @doomed = live_files - @kept.keys
    end

    def complete!
      return if @not_modified

      attic_doomed!
      @kept.each { |rel, bytes| write!(rel, bytes) }
      @doomed.each { |rel| FileUtils.rm_f(File.join(@dir, rel)) }
      write_state!
    end

    private

    # -- the archive structure -----------------------------------------------------

    def archive_size
      _body, headers = ranged(0, 0)
      total = headers["content-range"].to_s[%r{/(\d+)\z}, 1]
      raise Error, "#{@url}: no Content-Range total on the size probe" unless total

      Integer(total)
    end

    # The EOCD record: the last 22 bytes when the archive has no comment
    # (the norm), else found by scanning the 64 KiB tail.
    def read_directory
      tail, = ranged([@size - EOCD_BYTES, 0].max, @size - 1)
      tail, = ranged([@size - TAIL_BYTES, 0].max, @size - 1) unless tail.start_with?(EOCD_SIGNATURE)
      eocd = tail.rindex(EOCD_SIGNATURE) or raise Error, "#{@url}: no End-Of-Central-Directory record"
      count, cd_size, cd_offset = tail.byteslice(eocd + 10, 10).unpack("vVV")
      raise Error, "#{@url}: a zip64 archive (unsupported)" if [cd_size, cd_offset].include?(ZIP64_32)

      @cd_offset = cd_offset
      directory, = ranged(cd_offset, cd_offset + cd_size - 1)
      @sha = Digest::SHA256.hexdigest(directory)
      entries = parse_directory(directory)
      raise Error, "#{@url}: directory lists #{entries.size} members, EOCD says #{count}" unless entries.size == count

      entries
    end

    def parse_directory(bytes)
      entries = []
      pos = 0
      while pos < bytes.bytesize
        unless bytes.byteslice(pos, 4) == CENTRAL_SIGNATURE
          raise Error, "#{@url}: bad central-directory signature at #{pos}"
        end

        entry, pos = directory_entry(bytes, pos)
        entries << entry
      end
      entries
    end

    def directory_entry(bytes, pos)
      flags, method, _time, _date, crc, csize, usize, nlen, xlen, clen =
        bytes.byteslice(pos + 8, 26).unpack("vvvvVVVvvv")
      offset = bytes.byteslice(pos + 42, 4).unpack1("V")
      raise Error, "#{@url}: a zip64 member (unsupported)" if [csize, usize, offset].include?(ZIP64_32)

      entry = Entry.new(name: bytes.byteslice(pos + 46, nlen).force_encoding(Encoding::UTF_8), compression: method,
                        flags: flags, crc32: crc, compressed_size: csize, uncompressed_size: usize,
                        local_header_offset: offset)
      [entry, pos + 46 + nlen + xlen + clen]
    end

    def single_top(entries)
      tops = entries.map { |entry| entry.name.split("/", 2).first }.uniq
      return nil unless tops.size == 1 && entries.all? { |entry| entry.name.include?("/") }

      "#{tops.first}/"
    end

    def read_members(chosen, spans)
      bytes = 0
      done = 0
      runs(chosen, spans).each do |run|
        block = run_block(run, spans)
        run.each do |rel, entry|
          @kept[rel] = extract(entry, spans[entry.local_header_offset], block: block)
          bytes += entry.compressed_size
          done += 1
          next unless (done % @progress_every).zero? || done == chosen.size

          @progress&.call(format("%<url>s: %<done>d/%<total>d members read (%<mb>.1f MB)\n",
                                 url: @url, done: done, total: chosen.size, mb: bytes / 1_000_000.0))
        end
      end
    end

    # The kept members grouped for reading: one member per group, or — when
    # coalescing — each run of kept members that lie back to back in the
    # archive (one member's span ends where the next one's local header
    # begins, so no excluded byte lies between), cut at the byte cap.
    def runs(chosen, spans)
      return chosen.map { |member| [member] } unless @coalesce

      chosen.sort_by { |_rel, entry| entry.local_header_offset }.each_with_object([]) do |member, groups|
        run = groups.last
        if run && joins?(run, member.last, spans)
          run << member
        else
          groups << [member]
        end
      end
    end

    def joins?(run, entry, spans)
      offset = entry.local_header_offset
      spans[run.last.last.local_header_offset] + 1 == offset &&
        spans[offset] - run.first.last.local_header_offset + 1 <= @coalesce_max_bytes
    end

    # One Range read of a run of two or more members: [first offset, bytes].
    def run_block(run, spans)
      return nil if run.size < 2

      first = run.first.last.local_header_offset
      [first, ranged(first, spans[run.last.last.local_header_offset]).first]
    end

    # {local header offset => last byte of that member}: a member's bytes
    # (header, name, extra, data, descriptor) end where the next member's
    # local header — or the central directory — begins.
    def spans(entries)
      starts = entries.map(&:local_header_offset).uniq.sort
      starts.each_with_index.to_h { |start, i| [start, (starts[i + 1] || @cd_offset) - 1] }
    end

    def extract(entry, last, block: nil)
      raise Error, "#{@url}: #{entry.name} is encrypted" if entry.flags.anybits?(1)

      kind = METHODS[entry.compression] or raise Error, "#{@url}: #{entry.name} uses method #{entry.compression}"
      data = member_data(entry, last, block)
      bytes = kind == :deflate ? Zlib::Inflate.new(-Zlib::MAX_WBITS).inflate(data) : data
      raise Error, "#{@url}: #{entry.name} fails its CRC-32" unless Zlib.crc32(bytes) == entry.crc32

      bytes
    rescue Zlib::Error => e
      raise Error, "#{@url}: #{entry.name} does not inflate (#{e.message})"
    end

    # The member's compressed bytes: one read of its span (or its slice of
    # a coalesced run's block), a second only when the span is too short
    # for the local header's own lengths.
    def member_data(entry, last, block = nil)
      first = entry.local_header_offset
      last = first + 29 if last.nil? || last < first + 29
      blob = block ? block.last.byteslice(first - block.first, last - first + 1).to_s : ranged(first, last).first
      raise Error, "#{@url}: bad local header for #{entry.name}" unless blob.byteslice(0, 4) == LOCAL_SIGNATURE

      nlen, xlen = blob.byteslice(26, 4).unpack("vv")
      start = 30 + nlen + xlen
      return "".b if entry.compressed_size.zero?
      return blob.byteslice(start, entry.compressed_size) if start + entry.compressed_size <= blob.bytesize

      ranged(first + start, first + start + entry.compressed_size - 1).first
    end

    # Bytes first..last of the archive: bounded retries of a transport
    # failure or 5xx; the error names the URL and the range.
    def ranged(first, last)
      pace!
      span = "bytes=#{first}-#{last}"
      attempt = 1
      begin
        response = range_response(span)
      rescue Transient => e
        raise Error, "#{@url} #{span}: #{e.message} (after #{attempt} attempts)" if attempt >= ATTEMPTS

        @sleeper.call(BACKOFF_SECONDS * attempt)
        attempt += 1
        retry
      end
      [response.body.to_s.b, response.headers]
    end

    # At least pace_seconds between the starts of two reads (off at 0).
    def pace!
      return unless @pace_seconds.positive?

      if @last_request_at
        wait = @pace_seconds - (@clock.call - @last_request_at)
        @sleeper.call(wait) if wait.positive?
      end
      @last_request_at = @clock.call
    end

    # One Range answer that is a 206 — through the fresh redirect target
    # when there is one (a refusal there drops it and asks the original
    # URL at once), else through the original URL.
    def range_response(span)
      if (target = fresh_target)
        response = range_get(target, span)
        return response if response.status == 206

        @resolved = nil
      end
      response, final = range_get(@url, span, final: true)
      check_status!(response, span)
      @resolved = [final, @clock.call] unless final == @url
      response
    end

    def fresh_target
      target, at = @resolved
      target if target && @clock.call - at < REDIRECT_REUSE_SECONDS
    end

    def range_get(url, span, final: false)
      response, last = RedirectFollow.get(url, http: @http, error: Transient, headers: { "Range" => span },
                                               accept: ANSWERED)
      final ? [response, last] : response
    end

    def check_status!(response, span)
      status = response.status
      return if status == 206
      raise Transient, "HTTP #{status}" if status >= 500

      raise Error, "#{@url} #{span}: the server answered a Range request with HTTP #{status} — refusing " \
                   "to read the whole archive"
    end

    # -- landing / retention ---------------------------------------------------------

    def unchanged?(rels)
      state = read_state
      state["sha256"] == @sha && state["url"] == @url && rels.all? { |rel| File.file?(File.join(@dir, rel)) }
    end

    def live_files
      return [] unless Dir.exist?(@dir)

      Dir.glob("**/*", base: @dir).select { |rel| File.file?(File.join(@dir, rel)) }
    end

    def write!(rel, bytes)
      target = File.join(@dir, rel)
      FileUtils.mkdir_p(File.dirname(target))
      File.binwrite("#{target}.tmp", bytes)
      File.rename("#{target}.tmp", target)
    end

    def attic_doomed!
      @doomed.each do |rel|
        source = File.join(@dir, rel)
        destination = File.join(@attic_dir, rel)
        next unless File.file?(source)
        next if File.exist?(destination)

        FileUtils.mkdir_p(File.dirname(destination))
        FileUtils.cp(source, destination)
        @atticked << rel
      end
      record_attic_manifest! unless @atticked.empty?
    end

    def record_attic_manifest!
      path = File.join(@attic_dir, GitFetch::ATTIC_MANIFEST)
      manifest = File.exist?(path) ? JSON.parse(File.read(path)) : {}
      pin = read_state["sha256"] || "pre-#{@sha}"
      @atticked.each { |rel| manifest[rel] ||= pin }
      File.write(path, JSON.pretty_generate(manifest))
    end

    def read_state
      path = File.join(@dir, STATE_FILE)
      File.file?(path) ? JSON.parse(File.read(path)) : {}
    rescue JSON::ParserError
      {}
    end

    def write_state!
      state = { "url" => @url, "sha256" => @sha, "size" => @size, "members" => @kept.keys.sort,
                "skipped" => @skipped, "fetched_at" => Time.now.utc.iso8601, "last_modified" => nil }
      File.write(File.join(@dir, STATE_FILE), JSON.pretty_generate(state))
    end
  end
end
