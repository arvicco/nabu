# frozen_string_literal: true

require "digest"
require "fileutils"
require "json"
require "tmpdir"
require "zlib"

require_relative "../byte_progress"
require_relative "../redirect_follow"
require_relative "../fetch/wiki_fetch"

module Nabu
  module Adapters
    # The wiktionary family's ONE shared download: kaikki.org's raw
    # wiktextract extraction of the English Wiktionary edition, filtered
    # by language into one JSONL per wiktionary shelf (a feature module —
    # zero catalog rows, the bridging / corpus-coranicum shape).
    #
    # == Why (the route change)
    #
    # The family used to GET kaikki's per-language files
    # (kaikki.org/dictionary/<Language>/kaikki.org-dictionary-<Lang>.jsonl).
    # Every language page now labels them, verbatim: "Download
    # postprocessed JSONL data for all word senses in the <Language>
    # dictionary … DEPRECATED, will be removed in the near future. This is
    # the data used specifically when building this website, and if you
    # wish to process the data yourself use the data found on this page"
    # (the raw-data page; read 2026-12-12). The tracking issue
    # (tatuylonen/wiktextract #1178, open since 2025-05-09) names the
    # successor: "It will not be replaced by anything else, and instead
    # users are encouraged to download the complete raw data file; all you
    # need to do is filter each line by the `lang_code` entry". This
    # module does exactly that, once for the whole family.
    #
    # == Upstream (read 2026-12-12)
    #
    # https://kaikki.org/dictionary/rawdata.html — "Download raw Wiktextract
    # data (JSONL, one object per line) (24.8GB) or compressed .gz (2.9GB)";
    # "This data is updated regularly (usually at least once a week)"; the
    # current copy "was extracted from the enwiktionary dump dated
    # 2026-10-01". HEAD of the .gz: 3,082,476,978 B, Last-Modified
    # 2026-10-30, ETag, Accept-Ranges: bytes (the plain .jsonl:
    # 26,613,558,507 B). The per-language files are cut from the same
    # extraction: ranged samples of the raw file (30 windows, 2026-12-12)
    # found every sampled record of every same-dump held language in its
    # per-language file, contiguous and in the same order (collision
    # groups included); the post-processing only regroups relation lists
    # and adds categories/ids the shelves never read.
    #
    # == The route
    #
    # fetch (this module):
    #   1. the .gz is downloaded RESUMABLY (Download below: a .part file +
    #      Range/If-Range against the ETag; an interrupted 3 GB GET picks up
    #      where it stopped), conditional on the Last-Modified pin;
    #   2. ONE streaming pass (Split below) writes split/<lang_code>.jsonl
    #      for every code the family reads (FAMILY_CODES, plus any code a
    #      shelf asked for since) — the raw lines byte-verbatim, in dump
    #      order, never the whole file in memory; progress on the
    #      compressed bytes read.
    # fetch (each shelf, WiktextractShelf): no network — it links its
    # split file into its own canonical dir under the file name it always
    # had, so discover, document ids and entry URNs do not move.
    #
    # LICENSE, verbatim kaikki.org/dictionary/ "Copyright and license":
    # "This data is made available under the same licenses as Wiktionary -
    # both CC-BY-SA and GFDL." → attribution.
    class Wiktextract < Nabu::Adapter
      SLUG = "wiktextract"
      DUMP_URL = "https://kaikki.org/dictionary/raw-wiktextract-data.jsonl.gz"
      DUMP_FILE = "raw-wiktextract-data.jsonl.gz"
      # The dump's pin (the FileFetch state shape: last_modified, sha256,
      # url — what the remote probe reads — plus etag and size).
      STATE_FILE = ".wiktextract-dump.json"
      SPLIT_DIR = "split"
      SPLIT_MANIFEST = "manifest.json"
      SPLIT_LOCK = ".split.lock"

      # Every Wiktionary lang_code a family shelf reads (each shelf's
      # .wiktextract_codes; test-guarded against the registry). One pass
      # splits them all; a code missing here still works — the shelf's
      # fetch splits it on demand (Wiktextract.ensure_split!).
      FAMILY_CODES = %w[
        aav-pro ain akk alg-pro ang ar arc arn ath-pro axm ber-pro bnt-pro bnt-sab-pro bo br bsk ca
        cau-nkh-pro ccs-gzn-pro ccs-pro cel-bry-pro cel-pro chg ckt cu cy dra-pro dum dv enm et ett
        eu euq-pro fa frm fro ga gd gem-pro gez gmh gmq-osw gmq-pro gmw-pro gmy goh got grc grk-pro
        gv hai hit hu iir-pro ine-bsl-pro ine-pro ine-toc-pro ira-pro itc-pro itl izh jpx-pro
        jpx-ryu-pro kca-pro ket kho kn ko koi kpv krl kw la lud map-pro mdf mga mhr mkh-vie-pro ml
        mnc mns-cen mns-nor mrj myv myz nai-mus-pro nci nio niv non oc odt ofs oge ojp okm okz olo
        omq-mxt-pro orv os osp osx ota otk oui pa peo phn pi pox poz-mly-pro poz-oce-pro poz-pol-pro
        poz-pro pra pro qfa-yen-pro sa sco se sem-pro sga sh si sit-bdi-pro sit-nas-pro sit-pro sjd
        sje sju sla-pro sma smi-pro smj smn sms sog sqj-pro sux syc syd-pro ta tai-pro te tpw
        trk-oat trk-pro tup-gua-pro tuw-pro txb tyz udm urj-fin-pro urj-prm-pro urj-pro vep vi vot
        vro wlm xbc xcl xgn-pro xlc xlu xng xpm xpr xpu xsa xto xum ykg yrk-tun yux za zh zko
        zle-ort zlw-ocs zlw-opl zlw-osk zlw-slv
        ain akk ang ar arc arn axm bnt-pro bo br bsk ca cel-bry-pro cel-pro chg ckt cu cy dum dv enm
        et ett eu euq-pro fa frm fro ga gd gem-pro gez gmh gmq-osw gmw-pro gmy goh got grc gv hai
        hit hu iir-pro ine-bsl-pro ine-pro ira-pro itc-pro itl izh jpx-pro jpx-ryu-pro ket kho kn ko
        koi kpv krl kw la lud mdf mga mhr ml mnc mns-cen mns-nor mrj myv myz nci nio niv non oc odt
        ofs oge ojp okm okz olo orv os osp osx ota otk oui pa peo phn pi pox poz-pro pra pro
        qfa-yen-pro ryu sa sco se sga sh si sit-pro sjd sje sju sla-pro sma smi-pro smj smn sms sog sux
        syc syd-pro ta te tpw trk-oat trk-pro txb tyz udm urj-fin-pro urj-prm-pro urj-pro vep vi vot
        vro wlm xbc xcl xlc xlu xng xpm xpr xpu xsa xto xum ykg yrk-tun yux za zh zko zle-ort
        zlw-ocs zlw-opl zlw-osk zlw-slv
      ].freeze

      LICENSE = "CC-BY-SA + GFDL (verbatim kaikki.org/dictionary/: \"This data is made available " \
                "under the same licenses as Wiktionary - both CC-BY-SA and GFDL.\")"

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "Wiktextract — kaikki.org's raw extraction of English Wiktionary (the wiktionary family's " \
              "shared download, split by language)",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: DUMP_URL,
        parser_family: "wiktionary-jsonl"
      )

      # One language's split file: its path, the sha256 of its bytes and
      # its record count.
      SplitFile = Data.define(:code, :path, :sha256, :records)

      class << self
        def manifest = MANIFEST

        # The probe HEADs the .gz: reachability + Last-Modified drift
        # against the dump pin.
        def remote_probe_strategy = :http_zip

        def http_probe_targets
          [Nabu::Adapter::HttpProbeTarget.new(
            label: DUMP_FILE, zip_url: DUMP_URL, metadata_url: nil, state_subdir: "", state_file: STATE_FILE
          )]
        end

        # The module's tree beside a shelf's +workdir+
        # (canonical/wiktionary-got → canonical/wiktextract).
        def dir_for(workdir) = File.expand_path(File.join(workdir, "..", SLUG))

        # The dump pin in +dir+; a Nabu::FetchError when no dump is held.
        def dump_state(dir)
          path = File.join(dir, STATE_FILE)
          unless File.file?(path) && File.file?(File.join(dir, DUMP_FILE))
            raise Nabu::FetchError, "no wiktextract dump at #{dir} — run `bin/nabu sync #{SLUG}` first " \
                                    "(the wiktionary shelves read its split; requires: [#{SLUG}])"
          end

          JSON.parse(File.read(path))
        end

        # The split files for +codes+ cut from the dump held in +dir+,
        # as { code => SplitFile }. Fresh splits are reused; a missing code
        # is split on demand (with every FAMILY_CODES member not yet held,
        # in the same pass), and when the dump changed since the last
        # pass every split code (and +codes+) is re-cut in ONE pass. One
        # pass at a time (an flock on the split dir: a second shelf waits,
        # then finds its file cut). A code no record carries splits to an
        # empty file (records 0) — the shelf placing it refuses.
        def ensure_split!(dir, codes:, progress: nil)
          dump = dump_state(dir)
          split_dir = File.join(dir, SPLIT_DIR)
          FileUtils.mkdir_p(split_dir)
          File.open(File.join(split_dir, SPLIT_LOCK), File::RDWR | File::CREAT, 0o644) do |lock|
            lock.flock(File::LOCK_EX)
            split_under_lock!(split_dir, File.join(dir, DUMP_FILE), dump, codes, progress)
          end
        end

        private

        def split_under_lock!(split_dir, dump_path, dump, codes, progress)
          record = read_manifest(split_dir)
          fresh = record["dump_sha256"] == dump["sha256"]
          held = fresh ? record.fetch("codes", {}).select { |code, _| File.file?(split_path(split_dir, code)) } : {}
          missing = codes - held.keys
          unless missing.empty?
            # A pass costs the whole dump whatever it cuts, so the family
            # codes not yet held ride it: a wave of new shelves is one pass.
            run = fresh ? (missing | (FAMILY_CODES - held.keys)) : (record.fetch("codes", {}).keys | codes)
            cut = Split.new(dump_path: dump_path, out_dir: split_dir, codes: run, progress: progress).run!
            held = held.merge(cut)
            write_manifest(split_dir, "dump_sha256" => dump["sha256"], "dump_last_modified" => dump["last_modified"],
                                      "codes" => held.sort.to_h)
          end
          codes.to_h { |code| [code, split_file(split_dir, code, held.fetch(code))] }
        end

        def split_file(split_dir, code, facts)
          SplitFile.new(code: code, path: split_path(split_dir, code), sha256: facts.fetch("sha256"),
                        records: facts.fetch("records"))
        end

        def split_path(split_dir, code) = File.join(split_dir, "#{code}.jsonl")

        def read_manifest(split_dir)
          path = File.join(split_dir, SPLIT_MANIFEST)
          File.file?(path) ? JSON.parse(File.read(path)) : {}
        rescue JSON::ParserError
          {}
        end

        def write_manifest(split_dir, record)
          path = File.join(split_dir, SPLIT_MANIFEST)
          File.write("#{path}.tmp", "#{JSON.pretty_generate(record)}\n")
          File.rename("#{path}.tmp", path)
        end
      end

      # A feature module: no documents of its own.
      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        nil
      end

      def parse(document_ref)
        raise Nabu::ParseError, "#{document_ref.id}: wiktextract is a feature module — its split files are read " \
                                "by the wiktionary shelves; parse is unreachable"
      end

      # Download (resumable, conditional) and split for the family.
      def fetch(workdir, progress: nil, force: false) # rubocop:disable Lint/UnusedMethodArgument
        FileUtils.mkdir_p(workdir)
        outcome = Download.new(url: DUMP_URL, dir: workdir, filename: DUMP_FILE, state_file: STATE_FILE,
                               progress: progress).sync!
        splits = self.class.ensure_split!(workdir, codes: FAMILY_CODES, progress: progress)
        dump = self.class.dump_state(workdir)
        notes = "#{outcome == :downloaded ? 'downloaded' : 'dump unchanged'} " \
                "(Last-Modified #{dump['last_modified']}); " \
                "#{splits.size} language files, #{splits.values.sum(&:records)} records"
        empty = splits.values.select { |split| split.records.zero? }.map(&:code)
        notes += "; no records for #{empty.join(', ')}" unless empty.empty?
        Nabu::FetchReport.new(sha: dump.fetch("sha256"), fetched_at: Time.now, notes: notes)
      end

      # The family's lang_code filter: ONE streaming pass over the dump
      # (gzip, multi-member safe, or plain JSONL) writing each wanted
      # code's records to <out_dir>/<code>.jsonl — the lines byte-verbatim
      # in dump order. A cheap regex keeps the JSON parse to lines that
      # mention a wanted code at all; the parse then reads the TOP-LEVEL
      # lang_code (a nested descendant/translation code never routes a
      # line). Files are staged beside the targets and renamed in at the
      # end, so an interrupted pass leaves the previous split in place.
      class Split
        # Re-render the progress line every this many lines.
        PROGRESS_EVERY = 2_000

        def initialize(dump_path:, out_dir:, codes:, progress: nil)
          @dump_path = dump_path
          @out_dir = out_dir
          @codes = codes.uniq.sort
          @bar = Wiktextract.byte_progress(progress)
        end

        # { code => { "sha256", "records", "bytes" } } for the codes cut.
        def run!
          staging = Dir.mktmpdir(".staging-", @out_dir)
          outs = @codes.to_h { |code| [code, Output.new(File.join(staging, "#{code}.jsonl"))] }
          begin
            scan!(outs)
          ensure
            outs.each_value(&:close)
          end
          outs.each { |code, out| File.rename(out.path, File.join(@out_dir, "#{code}.jsonl")) }
          outs.transform_values(&:facts)
        ensure
          FileUtils.remove_entry(staging) if staging && Dir.exist?(staging)
        end

        private

        def scan!(outs)
          pattern = /"lang_code":\s*"(?:#{@codes.map { |code| Regexp.escape(code) }.join('|')})"/
          size = File.size(@dump_path)
          @bar.phase("wiktextract split (#{@codes.size} languages)", total: size, count: 1)
          @bar.entry(File.basename(@dump_path), bytes: size)
          @bar.watch do
            File.open(@dump_path, "rb") do |raw|
              read = 0
              each_line(raw) do |line, number|
                if (number % PROGRESS_EVERY).zero?
                  @bar.add(raw.pos - read)
                  read = raw.pos
                end
                route(line, number, outs) if line.match?(pattern)
              end
              @bar.add(size - read)
            end
          end
          @bar.finish
        end

        def route(line, number, outs)
          out = outs[JSON.parse(line.dup.force_encoding(Encoding::UTF_8))["lang_code"]]
          out&.write(line.end_with?("\n") ? line : "#{line}\n".b)
        rescue JSON::ParserError => e
          raise Nabu::FetchError, "wiktextract: malformed JSON at line #{number} of #{@dump_path}: #{e.message}"
        end

        # Lines of the dump (binary) with their 1-based numbers. A gzip file may
        # hold several members back to back (Zlib reads one at a time).
        def each_line(raw)
          number = 0
          unless gzip?(raw)
            raw.each_line { |line| yield line, number += 1 }
            return
          end

          loop do
            gz = Zlib::GzipReader.new(raw, encoding: Encoding::BINARY)
            gz.each_line { |line| yield line, number += 1 }
            unused = gz.unused
            gz.finish
            break if unused.nil?

            raw.seek(-unused.bytesize, IO::SEEK_CUR)
          end
        rescue Zlib::Error => e
          raise Nabu::FetchError, "wiktextract: #{@dump_path} is not a readable gzip stream: #{e.message}"
        end

        def gzip?(raw)
          magic = raw.read(2)
          raw.rewind
          magic == "\x1F\x8B".b
        end

        # One code's staged output: the file, its running sha256 and counts.
        class Output
          attr_reader :path

          def initialize(path)
            @path = path
            @io = File.open(path, "wb")
            @sha = Digest::SHA256.new
            @records = 0
            @bytes = 0
          end

          def write(line)
            @io.write(line)
            @sha << line
            @records += 1
            @bytes += line.bytesize
          end

          def close
            @io.close unless @io.closed?
          end

          def facts = { "sha256" => @sha.hexdigest, "records" => @records, "bytes" => @bytes }
        end
      end

      # The resumable single-file GET (the 3 GB dump): HEAD for size,
      # Last-Modified and ETag; unchanged pin + file on disk → nothing to
      # do; otherwise the body streams into <file>.part, and a .part left
      # by an interrupted run resumes with Range/If-Range (a server that
      # answers 200 instead restarts the file from byte 0). The finished
      # file is size-checked, hashed and renamed into place, and the pin
      # written — the FileFetch state shape plus etag/size.
      class Download
        def initialize(url:, dir:, filename:, state_file:, progress: nil, http: Nabu::FileFetch.default_http)
          @url = url
          @dir = dir
          @filename = filename
          @state_file = state_file
          @http = http
          @progress = progress
          @bar = Wiktextract.byte_progress(progress)
        end

        # :downloaded when a new body landed, :unchanged when the pin still
        # matches.
        def sync!
          remote = head!
          return :unchanged if current?(remote)

          download_part!(remote)
          sha = hash_part!(remote.fetch(:size))
          File.rename(part_path, target_path)
          FileUtils.rm_f(part_meta_path)
          write_state!(remote, sha)
          :downloaded
        end

        private

        def target_path = File.join(@dir, @filename)
        def part_path = "#{target_path}.part"
        def part_meta_path = "#{part_path}.json"

        def head!
          response = @http.head(@url, nil, { "User-Agent" => Nabu::WikiFetch::USER_AGENT })
          unless response.status == 200
            raise Nabu::FetchError, "wiktextract: HEAD #{@url} answered HTTP #{response.status}"
          end

          size = Integer(response.headers["content-length"].to_s, exception: false)
          raise Nabu::FetchError, "wiktextract: HEAD #{@url} carries no Content-Length" unless size&.positive?

          { size: size, last_modified: response.headers["last-modified"], etag: response.headers["etag"] }
        rescue Faraday::Error => e
          raise Nabu::FetchError, "wiktextract: transport error for HEAD #{@url}: #{e.message}"
        end

        def current?(remote)
          state = read_json(File.join(@dir, @state_file))
          File.file?(target_path) && state["last_modified"] == remote[:last_modified] &&
            state["size"] == remote[:size]
        end

        # The .part resumes only when it was started against the same
        # upstream body (etag + Last-Modified + size).
        def resume_offset(remote)
          return 0 unless File.file?(part_path)

          meta = read_json(part_meta_path)
          same = %w[etag last_modified size].all? { |key| meta[key] == remote[key.to_sym] }
          offset = File.size(part_path)
          same && offset <= remote[:size] ? offset : 0
        end

        def download_part!(remote)
          offset = resume_offset(remote)
          File.write(part_meta_path, JSON.generate(remote.transform_keys(&:to_s)))
          @bar.phase("wiktextract download", total: remote[:size], count: 1)
          @bar.entry(@filename, bytes: remote[:size])
          @bar.add(offset)
          stream!(offset, remote) if offset < remote[:size]
          @bar.finish
          got = File.size(part_path)
          return if got == remote[:size]

          raise Nabu::FetchError, "wiktextract: #{@url} ended at #{got} of #{remote[:size]} bytes — " \
                                  "re-run the sync to resume from the .part file"
        end

        # Named the house way: the host serves an HTTP library's default
        # client name at about a fifteenth of the speed (measured 2026-12-12).
        def stream!(offset, remote)
          headers = { "User-Agent" => Nabu::WikiFetch::USER_AGENT }
          if offset.positive?
            headers["Range"] = "bytes=#{offset}-"
            headers["If-Range"] = remote[:etag] || remote[:last_modified]
          end
          File.open(part_path, offset.positive? ? "ab" : "wb") do |file|
            sink = lambda do
              first = true
              proc do |chunk, _received, env|
                if first
                  first = false
                  restart!(file) if offset.positive? && env.respond_to?(:status) && env.status == 200
                end
                file.write(chunk)
                @bar.add(chunk.bytesize)
              end
            end
            @bar.watch do
              Nabu::RedirectFollow.get(@url, http: @http, error: Nabu::FetchError, headers: headers,
                                             accept: [200, 206], stream: sink)
            end
          end
        end

        # The server ignored the Range (a changed body or no range support):
        # the bytes start again from zero.
        def restart!(file)
          file.truncate(0)
          file.rewind
        end

        def hash_part!(size)
          sha = Digest::SHA256.new
          @bar.phase("wiktextract checksum", total: size, count: 1)
          @bar.entry(@filename, bytes: size)
          File.open(part_path, "rb") do |io|
            while (block = io.read(4 * 1024 * 1024))
              sha << block
              @bar.add(block.bytesize)
            end
          end
          @bar.finish
          sha.hexdigest
        end

        def write_state!(remote, sha)
          state = { "last_modified" => remote[:last_modified], "etag" => remote[:etag], "size" => remote[:size],
                    "sha256" => sha, "url" => @url }
          File.write(File.join(@dir, @state_file), "#{JSON.pretty_generate(state)}\n")
        end

        def read_json(path)
          File.file?(path) ? JSON.parse(File.read(path)) : {}
        rescue JSON::ParserError
          {}
        end
      end

      # A ByteProgress speaking through a fetch's +progress+ callable (one
      # plain line per interval — a fetch's channel is a log, not a
      # terminal); the no-op stand-in without one.
      def self.byte_progress(progress)
        return Nabu::ByteProgress::Null.new if progress.nil?

        Nabu::ByteProgress.new(io: ProgressIO.new(progress), tty: false)
      end

      # The IO face ByteProgress writes to, forwarding to the callable.
      class ProgressIO
        def initialize(progress)
          @progress = progress
        end

        def puts(line) = @progress.call("#{line}\n")
        def print(text) = @progress.call(text)
      end
    end
  end
end
