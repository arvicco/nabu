# frozen_string_literal: true

require "digest"
require "fileutils"
require "json"
require "tmpdir"
require "faraday"

require_relative "../redirect_follow"
require_relative "../zip_reader"

module Nabu
  # Non-destructive HTTP-zip download-and-unpack — the first NON-git fetch
  # path (P10-1; architecture §8). ORACC's open data ships as a per-project
  # zip over plain HTTP (no git repo holds it), so the GitFetch machinery does
  # not apply — but the retention contract does, verbatim: files present
  # locally but absent from a fresh unpack are preserved under the attic with
  # a sha manifest before the live tree changes, first copy wins, and the
  # caller's mass-deletion guard runs BETWEEN download and any tree mutation.
  #
  # == The GitFetch mirror
  #
  #   prepare!     GET the zip (conditionally — see change detection below)
  #                and unpack it into a private staging dir; the live tree is
  #                untouched. Upstream deletions are computed as the set of
  #                live files absent from the staged tree.
  #   [guard]      the caller's breaker runs between the phases: raising here
  #                aborts with the live tree byte-unchanged (no attic writes).
  #   complete!    copy each doomed file into the attic (first copy wins,
  #                manifest records the sha it vanished at), then copy the
  #                staged tree over the live one and delete the doomed files
  #                — the upstream deletion happens only AFTER retention.
  #                A held NON-EMPTY file the new build ships EMPTY (the
  #                Oracc lexical build of 2026-10-28: 716 zero-byte tablet
  #                files) is kept the same way: its last good copy goes to
  #                the attic before the empty one lands (#emptied).
  #
  # Single-project sources use the one-shot ::sync!; multi-project adapters
  # (Oracc) drive the phases themselves so ALL projects are prepared and
  # guarded before ANY project's tree changes (the UD choreography).
  #
  # == Change detection: Last-Modified, not shas
  #
  # ORACC serves `Last-Modified`; there is no upstream sha to diff against.
  # The header from each successful fetch is stored in a `.zip-fetch.json`
  # state file inside +dir+ (alongside the zip body's sha256 — the pin the
  # FetchReport carries) and replayed as `If-Modified-Since`; a 304 means the
  # tree is current and nothing is touched. The state file and the attic are
  # never treated as upstream deletions.
  #
  # The GET follows redirects (RedirectFollow — figshare's ndownloader 302s
  # every artifact to a rotating S3 mirror, the 2026-07-18 diorisis
  # incident); If-Modified-Since rides every hop, a 304 is honored whether
  # it arrives pre-redirect or from the mirror, and the state file keys off
  # the ORIGINAL url, never the redirect target.
  #
  # == The attic manifest
  #
  # Same filename and shape as GitFetch's (GitFetch::ATTIC_MANIFEST,
  # relative path → sha, first record wins) — deliberately: the adapter base
  # class's attic rediscovery reads that manifest generically, so zip-fetched
  # sources get RETIRED_SHA_KEY annotations for free. The recorded sha is the
  # sha256 of the zip build the file vanished at (the closest analog of
  # GitFetch's FETCH_HEAD).
  #
  # Zip layout: ORACC zips carry a single top-level directory (rimanum/…);
  # when the staged unpack has exactly one entry and it is a directory, its
  # CONTENTS become the tree (the project dir maps onto +dir+ directly);
  # otherwise the unpack root itself is the tree. Unzipping goes through
  # Nabu::Shell.run + the system `unzip` (no new gem — house rule).
  #
  # == Fallback host (P46-3)
  #
  # Distinct from the redirect follow: upstream never POINTS at a mirror —
  # the CALLER registers a known-good +fallback_url+ (the 2026-07 ORACC
  # outage: oracc.museum.upenn.edu down for days while the LMU mirror
  # oracc.ub.uni-muenchen.de served every project zip). The fallback is
  # tried only after the primary HARD-fails (non-2xx/304 status, transport
  # error, timeout); a healthy primary never touches it. Identity — the
  # state file, sha pins, and the caller's FetchReport keys — stays on the
  # PRIMARY url, so a mirror-served sync pins exactly like a primary-served
  # one (the hosts' Last-Modified values may differ; the worst case is one
  # honest re-download, never staleness). Multi-project adapters share one
  # Failover memo across their fetches: after one hard failure the whole
  # run goes straight to the mirror — a fully-down primary costs ONE
  # timeout, not one per project.
  class ZipFetch
    # HTTP-level failure (non-200/304, transport error). Adapters wrap it in
    # Nabu::FetchError like they wrap Shell::Error from git/unzip.
    class Error < Nabu::Error; end

    STATE_FILE = ".zip-fetch.json"

    # Archive kinds unpack! understands. :zip is the historical default;
    # :tar_gz (P80-5, the ReF Zenodo deposit) unpacks via the system `tar`
    # — no salvage path (the P78-r4 junk-name failure is a zip/APFS
    # phenomenon; a tar that `tar` cannot read is honestly broken).
    # :zip_bsdtar (P160, the NOSCEMUS Digital Sourcebook) unpacks a zip via
    # bsdtar (libarchive, macOS-native; libarchive-tools on CI), which
    # honors the Info-ZIP Unicode Path extra field (0x7075): that deposit
    # names 183 members in CP437 bytes with the real UTF-8 name in the
    # extra field, which `unzip` ignores (exit 50 on APFS) and the salvage
    # reader would then DROP. No salvage path here either: a zip bsdtar
    # cannot read is honestly broken.
    ARCHIVE_KINDS = %i[zip tar_gz zip_bsdtar].freeze

    # The shared primary-host memo for a multi-project run (see class note).
    # Once ANY sharing fetch marks the primary down, the rest of the run
    # skips it and goes straight to the fallback.
    class Failover
      def initialize
        @primary_down = false
      end

      def primary_down!
        @primary_down = true
      end

      def primary_down?
        @primary_down
      end
    end

    # What one completed sync did: the zip body's sha256 (the pin), the
    # relative paths newly copied into the attic, whether upstream said
    # 304 (sha then repeats the stored pin; nothing was touched), and the
    # held non-empty files the new build shipped empty (#emptied).
    Result = Data.define(:sha, :atticked, :not_modified, :emptied)

    # Directory of extra CA certificates vendored with the repo. Some
    # upstreams (oracc.museum.upenn.edu, first hit 2026-07-09) serve an
    # incomplete TLS chain — leaf only, intermediate missing. macOS curl
    # papers over that by AIA-fetching the intermediate; Ruby's OpenSSL does
    # not, so verification fails. Vendoring the PUBLIC intermediate (it still
    # chains to a root in the default store — nothing is trusted that wasn't)
    # closes the chain. Provenance/fingerprints: config/certs/README.md.
    EXTRA_CERTS_DIR = File.expand_path("../../../config/certs", __dir__)

    # Default connection for real fetches: verify_peer with a store that is
    # the system defaults PLUS the vendored intermediates. Tests inject
    # +http:+ doubles and never hit this.
    def self.default_http
      @default_http ||= Faraday.new(ssl: { verify: true, cert_store: extra_cert_store })
    end

    # add_file puts the vendored intermediates into the trusted store, which
    # is safe because OpenSSL ends a verification path only at a
    # self-signed certificate unless X509_V_FLAG_PARTIAL_CHAIN is set (never
    # set here): an intermediate is chain material, and the path still has
    # to reach a system root. Passing them per connection instead is not
    # open to us — Net::HTTP's extra_chain_cert is the CLIENT's own chain,
    # sent to the server, and plays no part in verifying the server.
    # Suite-checked: each PEM verifies against the system roots and verifies
    # nothing in a store without them (ZipFetchExtraCertsTest).
    def self.extra_cert_store
      store = OpenSSL::X509::Store.new
      store.set_default_paths
      Dir.glob(File.join(EXTRA_CERTS_DIR, "*.pem")).each { |pem| store.add_file(pem) }
      store
    end

    # One-shot fetch for a single zip. +guard+, when given, is called with
    # the absolute live-tree paths the fresh unpack would delete — BEFORE any
    # tree mutation — and may raise (Nabu::SyncAborted) to abort.
    def self.sync!(url:, dir:, attic_dir:, http: default_http, progress: nil, guard: nil,
                   fallback_url: nil, failover: nil, keep: [], archive: :zip)
      fetch = new(url: url, dir: dir, attic_dir: attic_dir, http: http, progress: progress,
                  fallback_url: fallback_url, failover: failover, keep: keep, archive: archive)
      begin
        fetch.prepare!
        guard&.call(fetch.doomed_paths)
        fetch.complete!
      ensure
        fetch.cleanup!
      end
      Result.new(sha: fetch.sha, atticked: fetch.atticked, not_modified: fetch.not_modified?,
                 emptied: fetch.emptied)
    end

    # +stream+ (P41-2, the 5.9 GB OpenITI artifact): download to a staging
    # FILE chunk by chunk — sha256 AND md5 minted incrementally, the body
    # never held in memory — instead of the default in-memory body. +keep+:
    # relative paths/prefixes under +dir+ that are NEVER treated as upstream
    # deletions (a sibling fetch arm's files inside the same workdir — the
    # OpenITI metadata TSV — must survive the zip tree swap).
    def initialize(url:, dir:, attic_dir:, http: self.class.default_http, progress: nil,
                   stream: false, keep: [], fallback_url: nil, failover: nil, archive: :zip)
      unless ARCHIVE_KINDS.include?(archive)
        raise ArgumentError, "unknown archive kind #{archive.inspect} (known: #{ARCHIVE_KINDS.join(', ')})"
      end

      @archive = archive
      @url = url
      @dir = dir
      @attic_dir = attic_dir
      @http = http
      @progress = progress
      @stream = stream
      @keep = keep
      @fallback_url = fallback_url
      @failover = failover
      @doomed_relpaths = []
      @emptied = []
      @atticked = []
      @staging = nil
      @tree = nil
      @not_modified = false
    end

    # Relative paths copied into the attic by complete! (first copies only).
    attr_reader :atticked

    # Relative paths of held NON-EMPTY files the new build ships as 0-byte
    # files, detected by prepare! (every one, whether or not an earlier fetch
    # already kept a copy). Their live copy turns empty like upstream's —
    # discovery skips an empty file as it always has — while complete! keeps
    # the last good copy in the attic exactly as a deleted file's, where the
    # adapter base's attic rediscovery reads it (a retained document). Not
    # counted in #atticked, which stays "upstream deleted".
    attr_reader :emptied

    # The sha256 of the fetched zip body; on a 304 the previously stored pin.
    attr_reader :sha

    # The md5 of the fetched zip body — stream mode only (Zenodo publishes
    # md5, not sha256; the OpenITI pins). nil on a 304 and in buffered mode.
    attr_reader :md5

    def not_modified?
      @not_modified
    end

    # Phase 1 — download and unpack into staging; live tree untouched.
    def prepare!
      response = @stream ? stream_zip! : buffer_zip!
      if response.status == 304
        @not_modified = true
        @sha = state["sha256"]
        return
      end

      @new_last_modified = response.headers["last-modified"]
      unpack!
      live = live_relpaths
      staged = staged_relpaths
      @doomed_relpaths = live - staged
      @emptied = (live & staged).select do |rel|
        File.empty?(File.join(@tree, rel)) && !File.empty?(File.join(@dir, rel))
      end.sort
    end

    # Absolute live-tree paths the fresh unpack would delete. Empty on 304
    # and on a fresh (no local tree) fetch.
    def doomed_paths
      @doomed_relpaths.map { |rel| File.join(@dir, rel) }
    end

    # Phase 2 — attic the doomed files, then swap the staged tree in, then
    # remove the directories the attic move emptied.
    def complete!
      unless @not_modified
        attic_doomed!
        copy_tree!
        @doomed_relpaths.each { |rel| FileUtils.rm_f(File.join(@dir, rel)) }
        write_state!
      end
      prune_empty_dirs!
    end

    # Remove the staging dir. ::sync! ensure-calls this; multi-project
    # callers must too (a guard abort would otherwise leak the tmpdir).
    def cleanup!
      FileUtils.remove_entry(@staging) if @staging && Dir.exist?(@staging)
      @staging = nil
    end

    private

    # Redirects followed (figshare 302s to a mirror); a 304 — first hop or
    # post-redirect — is a terminal answer, not an error. A hard failure
    # (5xx, transport error, timeout) retries once against the registered
    # fallback host — see the class note; without a fallback it raises as
    # before.
    def get_zip(stream: nil)
      return request_zip(@fallback_url, stream: stream) if @fallback_url && @failover&.primary_down?

      begin
        request_zip(@url, stream: stream)
      rescue Error => e
        raise unless @fallback_url

        @failover&.primary_down!
        @progress&.call("Primary failed (#{e.message}); retrying via fallback #{@fallback_url}…\n")
        request_zip(@fallback_url, stream: stream)
      end
    end

    def request_zip(url, stream: nil)
      @progress&.call("Downloading #{url}…\n")
      response, = RedirectFollow.get(url, http: @http, error: Error,
                                          headers: conditional_headers, accept: [200, 304],
                                          stream: stream, tries: RedirectFollow::TRANSIENT_TRIES)
      response
    end

    # The default download: whole body in memory (fine for the tens-of-MB
    # artifacts every pre-P41 source ships).
    def buffer_zip!
      response = get_zip
      return response if response.status == 304

      body = response.body.to_s.b
      @sha = Digest::SHA256.hexdigest(body)
      File.binwrite(download_path, body)
      response
    end

    # Stream mode: chunks land in the staging file as they arrive, sha256 +
    # md5 minted incrementally. The per-hop sink factory truncates the file
    # and resets the digests at the start of every hop, so a redirect hop's
    # body can never pollute the terminal artifact. Some transports ignore
    # on_data and buffer anyway — the fallback keeps the contract honest.
    def stream_zip!
      sha_digest = Digest::SHA256.new
      md5_digest = Digest::MD5.new
      response = nil
      File.open(download_path, "wb") do |file|
        sink = lambda do
          file.truncate(0)
          file.rewind
          sha_digest.reset
          md5_digest.reset
          proc { |chunk, _received| write_chunk(chunk, file, sha_digest, md5_digest) }
        end
        response = get_zip(stream: sink)
        return response if response.status == 304

        streamed_bytes = file.size
        fallback = response.body.to_s.b
        write_chunk(fallback, file, sha_digest, md5_digest) if streamed_bytes.zero? && !fallback.empty?
      end
      @sha = sha_digest.hexdigest
      @md5 = md5_digest.hexdigest
      response
    end

    def write_chunk(chunk, file, *digests)
      file.write(chunk)
      digests.each { |digest| digest << chunk }
    end

    # If-Modified-Since only when a previous fetch stored Last-Modified AND
    # the tree is actually on disk (a wiped tree must re-download).
    def conditional_headers
      last_modified = state["last_modified"]
      return {} unless last_modified && Dir.exist?(@dir)

      { "If-Modified-Since" => last_modified }
    end

    def state
      path = File.join(@dir, STATE_FILE)
      return {} unless File.file?(path)

      JSON.parse(File.read(path))
    rescue JSON::ParserError
      {}
    end

    def write_state!
      state = { "last_modified" => @new_last_modified, "sha256" => @sha, "url" => @url }
      File.write(File.join(@dir, STATE_FILE), JSON.pretty_generate(state))
    end

    def staging
      @staging ||= Dir.mktmpdir("nabu-zip-fetch")
    end

    def download_path
      File.join(staging, "download.zip")
    end

    def unpack!
      unpacked = File.join(staging, "unpacked")
      if @archive == :tar_gz || @archive == :zip_bsdtar
        FileUtils.mkdir_p(unpacked)
        tool, flags = @archive == :tar_gz ? %w[tar -xzf] : %w[bsdtar -xf]
        begin
          Shell.run(tool, flags, download_path, "-C", unpacked)
        rescue Shell::Error => e
          raise Error, "#{tool} unpack failed: #{e.message}"
        end
        @tree = tree_root(unpacked)
        return
      end
      begin
        Shell.run("unzip", "-q", download_path, "-d", unpacked)
      rescue Shell::Error => e
        # P78-r4 (the goryeosa-jeoryo live crash): unzip exit-50s when a
        # member's NAME is bytes APFS cannot hold (the dump's CP949-
        # mojibake .jpg). Fall back to the in-process ZipReader — names
        # stay binary there — extract every extractable member, and skip
        # the impossible ones LOUDLY. A salvage that extracts nothing
        # re-raises: that zip really is unusable.
        salvage_unpack!(unpacked, e)
      end
      @tree = tree_root(unpacked)
    end

    def salvage_unpack!(unpacked, unzip_error)
      reader = Nabu::ZipReader.new(File.binread(download_path))
      skipped = []
      extracted = 0
      reader.entries.each do |entry|
        name = entry.name.dup.force_encoding(Encoding::UTF_8)
        next skipped << entry.name.inspect unless name.valid_encoding?
        next if name.end_with?("/")
        raise Error, "zip member escapes the unpack root: #{name.inspect}" if
          name.start_with?("/") || name.split("/").include?("..")

        dest = File.join(unpacked, name)
        FileUtils.mkdir_p(File.dirname(dest))
        File.binwrite(dest, reader.extract(entry))
        extracted += 1
      end
      raise Error, "unzip failed (#{unzip_error.message}) and the salvage reader extracted nothing" if extracted.zero?

      @progress&.call("unzip failed (#{unzip_error.message}); in-process salvage extracted " \
                      "#{extracted} member(s), skipped #{skipped.size} junk-named: " \
                      "#{skipped.join(', ')}\n")
    rescue Nabu::ZipReader::Error => e
      raise Error, "unzip failed (#{unzip_error.message}); salvage reader also failed: #{e.message}"
    end

    # The staged tree root: the single top-level directory when the zip
    # carries one (the ORACC shape), else the unpack root itself.
    def tree_root(unpacked)
      entries = Dir.children(unpacked).sort
      only = entries.size == 1 && File.join(unpacked, entries.first)
      only && File.directory?(only) ? only : unpacked
    end

    def staged_relpaths
      relative_files(@tree)
    end

    # Live files that upstream could delete: everything under +dir+ except
    # the state file, (when nested inside) the attic, and the caller's
    # declared +keep+ paths.
    def live_relpaths
      return [] unless Dir.exist?(@dir)

      attic_prefix = attic_relprefix
      relative_files(@dir).reject do |rel|
        rel == STATE_FILE || (attic_prefix && rel.start_with?(attic_prefix)) || kept?(rel)
      end
    end

    # Is +rel+ under one of the caller's keep paths (an exact file or a
    # directory prefix)?
    def kept?(rel)
      @keep.any? do |entry|
        prefix = entry.delete_suffix("/")
        rel == prefix || rel.start_with?("#{prefix}/")
      end
    end

    def attic_relprefix
      dir = File.expand_path(@dir)
      attic = File.expand_path(@attic_dir)
      return nil unless attic.start_with?("#{dir}#{File::SEPARATOR}")

      "#{attic.delete_prefix("#{dir}#{File::SEPARATOR}")}#{File::SEPARATOR}"
    end

    def relative_files(root)
      Dir.glob("**/*", File::FNM_DOTMATCH, base: root)
         .reject { |rel| rel.end_with?(".") }
         .select { |rel| File.file?(File.join(root, rel)) }
    end

    # First copy wins — the text as first scrapped is the retained asset —
    # and the manifest records the zip sha each file vanished at (first
    # record wins too), in GitFetch's exact format so the adapter base
    # class's attic rediscovery reads it generically.
    # The emptied files' last good copies ride the same rule (#emptied).
    def attic_doomed!
      @atticked = keep_in_attic(@doomed_relpaths)
      kept = @atticked + keep_in_attic(@emptied)
      record_manifest!(kept) unless kept.empty?
    end

    # Copy each held file into the attic unless a copy is already there;
    # returns the relative paths newly copied.
    def keep_in_attic(relpaths)
      relpaths.select do |rel|
        source = File.join(@dir, rel)
        destination = File.join(@attic_dir, rel)
        next false unless File.file?(source)
        next false if File.exist?(destination)

        FileUtils.mkdir_p(File.dirname(destination))
        FileUtils.cp(source, destination)
        true
      end
    end

    def record_manifest!(relpaths)
      path = File.join(@attic_dir, GitFetch::ATTIC_MANIFEST)
      manifest = File.exist?(path) ? JSON.parse(File.read(path)) : {}
      relpaths.each { |rel| manifest[rel] ||= @sha } # first record wins
      File.write(path, JSON.pretty_generate(manifest))
    end

    # Remove every empty directory under +dir+, deepest first: the skeleton
    # an attic move leaves when upstream drops or renames a directory (a
    # new zip renaming its top directory would otherwise leave the old one
    # standing EMPTY beside the new, read first as a corpus of nothing).
    # copy_tree! copies files only, so an empty directory in the live tree
    # is always such a leftover — which is why a 304 runs this too, healing
    # a skeleton an earlier fetch left (no file changes; tree identity is
    # file-based). Never +dir+ itself, never the attic or anything in it,
    # never a declared keep path; Dir.rmdir refuses a non-empty directory
    # by construction.
    def prune_empty_dirs!
      return unless Dir.exist?(@dir)

      attic_prefix = attic_relprefix
      Dir.glob("**/", File::FNM_DOTMATCH, base: @dir)
         .map { |rel| rel.delete_suffix("/") }
         .reject { |rel| rel.empty? || rel.split("/").any? { |part| %w[. ..].include?(part) } }
         .reject { |rel| (attic_prefix && "#{rel}/".start_with?(attic_prefix)) || kept?(rel) }
         .sort_by { |rel| -rel.count("/") }
         .each { |rel| remove_if_empty(File.join(@dir, rel)) }
    end

    def remove_if_empty(path)
      Dir.rmdir(path) if Dir.empty?(path)
    rescue Errno::ENOTEMPTY, Errno::ENOENT
      nil
    end

    # A zip can carry members without the owner-write bit (TLHdig 0.4 has
    # two); the extracted copy keeps that mode, and the next fetch could not
    # overwrite it in place. The held copy is replaced, never written into.
    def copy_tree!
      staged_relpaths.each do |rel|
        destination = File.join(@dir, rel)
        FileUtils.mkdir_p(File.dirname(destination))
        FileUtils.rm_f(destination) if File.file?(destination) && !File.writable?(destination)
        FileUtils.cp(File.join(@tree, rel), destination)
      end
    end
  end
end
