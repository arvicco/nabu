# frozen_string_literal: true

require "digest"
require "fileutils"
require "json"
require "yaml"

require_relative "../errors"
require_relative "../fetch/zip_fetch"
require_relative "../fetch/hf_rows_fetch"
require_relative "../redirect_follow"
require_relative "../normalize"
require_relative "source_read"

module Nabu
  module Adapters
    # comma: CoMMA — machine-read (HTR) text of medieval manuscripts in
    # Latin and Old French (some Italian), 801–1600, harvested by
    # Thibault Clérice (Inria; funded by Inria, COLaF and the BnF DataLab's
    # ParamHTRs) over IIIF from Biblissima+'s partners — the IRHT's
    # BVMM/ARCA, Gallica, e-codices, the Bayerische Staatsbibliothek and
    # others — segmented with YOLOv11 + SegmOnto and read with Kraken's
    # CATMuS models. Published on Hugging Face as comma-project/comma-jsonl.
    #
    # == The census (HF API + ranged reads, 2026-12-11)
    #
    # Revision dfaacb6e79900e09f14a9fcd1fb13a1d595c2e0a (main; last
    # modified 2025-11-21). Nine files: README.md (the card), .gitattributes
    # and seven JSONL parts parts_0000 … parts_0006.jsonl, 2.1–4.7 GB each,
    # 26,820,995,350 bytes in all (LFS; the tree API gives each part's
    # sha256 — the all scope's per-part pin). The card: "over 2.5 billion
    # tokens from more than 23,000 manuscripts"; "one line = one
    # digitization of a manuscript (manuscript can be represented by more
    # than one digitization)". No parquet conversion exists (the
    # datasets-server's config-parquet job failed), so no row API.
    #
    # Each line's keys, in this order (every one of 927 lines read from
    # fifteen 40 MB windows over the seven parts): biblissima_id (the
    # Biblissima+ entity URL), iiif_manifest, notBefore, notAfter,
    # shelfmark ("City. Library[, department], call number"), tokens,
    # language_source (the catalogues' raw labels), language_normalized
    # (ISO 639-2/B list), language_recategorized, language_categorized
    # (the project's fastText class of the TEXT: Truly/Massively Latin,
    # French or bilingual, Ambiguous, Massively Other), text (the main-zone
    # lines, "\n"-joined, no page breaks), margins (the marginal zone's
    # lines), lines, pages. The card's scopecontent column is NOT in the
    # shipped lines; no origin place is carried. The metadata precede the
    # text, which is why a line's head is enough for the index. Lines run
    # 0.5 KB to 8.5 MB (median 171 KB, mean 610 KB in the census).
    #
    # == License (verbatim, the dataset card at the pinned revision)
    #
    # Card YAML "license: cc-by-4.0"; prose "**License:** CC-BY 4.0".
    # Class attribution; credit the project and the holding libraries.
    #
    # == The scope: a declared sample first (owner ruling 2026-12-11)
    #
    # The selection is tracked config, config/comma/selection.yml: +scope+
    # "sample" fetches only the manuscripts the tracked list
    # config/comma/sample.tsv names (200), each by ONE ranged GET of
    # exactly its line (part, byte offset, length at the pinned revision —
    # 91,207,025 bytes for the 200); "all" downloads the seven parts whole
    # (26.8 GB, sha256-pinned) and indexes them. Widening is the one
    # +scope+ line. The fetch vendors the selection it acted on into the
    # workdir (selection.json) and discovery reads THAT copy, so the
    # canonical identity covers it.
    #
    # The sample (drawn 2026-12-11 from the 927-line window census): the
    # catalogue names exactly one language, lat or fre, and the dataset's
    # own text class agrees; at least 200 tokens; a line of at most 3 MB.
    # Latin 130 and French 70, spread evenly over the centuries of
    # notBefore (Latin 9th–16th, 16–17 each; French 13th–16th: all 12 of
    # the 13th and of the 14th century, 23 each of the 15th and 16th);
    # inside a stratum round-robin over holding libraries (99 libraries in
    # all). 12,665,411 tokens / 1,898,826 lines upstream's own counts.
    #
    # Upstream's delivery grains: the part (a JSONL file) → the line (one
    # digitization). The adapter takes the MANUSCRIPT (biblissima_id) as
    # the document: in the all scope a manuscript's digitizations (none
    # seen in the census, the card names them) join one document, the
    # second's passages cited d2.<n>. Rejected grains: in the all scope a
    # line with no token (skipped by rule, counted); the card is kept as
    # dataset-card.md; .gitattributes is not read. The project's sibling
    # datasets (deep-jsonl: per page and line with coordinates and scores,
    # ~65 GB; alto-dataset: ALTO XML) are other publications, not read.
    #
    # == The passage grain: blocks of upstream lines
    #
    # The text carries no page or column breaks — only the manuscript's
    # recognized lines, in reading order. A passage is a block of
    # LINES_PER_PASSAGE (20) consecutive lines cited by its ordinal (…:3 =
    # lines 41–60, annotated "lines"); blank blocks mint nothing and keep
    # their ordinal. The margins field rides after the main text in blocks
    # of its own (…:m1, annotated zone margin).
    #
    # == HTR, not an edition (declared)
    #
    # Uncorrected HTR: the LREC 2026 paper reports a mean character error
    # rate of 9.7%; abbreviation marks, MUFI private-use characters and
    # misreadings ride as recognized (canonical means canonical). The text
    # is NFC-normalized at the boundary, nothing else. text_nature
    # "machine-htr".
    #
    # == Axes (aggressive mining)
    #
    # - date — notBefore/notAfter, the witness's copying date (no class:
    #   the artifact's own date). The card warns some providers write 800
    #   for the 9th century; kept as given, raw beside.
    # - place — none: no origin is carried. The shelfmark's city and
    #   library are the PRESENT holding (holding_place, holding_library) —
    #   metadata, never a place claim.
    # - kind — none: no genre field (the card's scopecontent is absent).
    # - language — ONE rule (self.language_for): the catalogue's code when
    #   it names exactly one; several codes → the text class (Latin or
    #   French) when it names one, else lat when listed, else the first.
    #   lat stays lat (date-band inference stages it by the witness date);
    #   French rides fro (closing by 1330), frm (inside 1330–1600) or, for
    #   an envelope straddling 1330, fro — the registry's parent of frm
    #   (the nabu-lects seam: fro [842, 1330], frm [1330, 1600]).
    class Comma < Nabu::Adapter
      SLUG = "comma"
      URN_PREFIX = "urn:nabu:comma:"
      REPO = "comma-project/comma-jsonl"
      REVISION = "dfaacb6e79900e09f14a9fcd1fb13a1d595c2e0a"
      API_URL = "https://huggingface.co/api/datasets/#{REPO}".freeze
      TREE_URL = "#{API_URL}/tree/#{REVISION}".freeze
      RESOLVE_URL = "https://huggingface.co/datasets/#{REPO}/resolve/#{REVISION}/%s".freeze
      SELECTION_PATH = File.expand_path("../../../config/comma/selection.yml", __dir__)

      CARD_FILE = "README.md"
      CARD_TARGET = "dataset-card.md"
      SELECTION_FILE = "selection.json"
      SAMPLE_DIR = "sample"
      PARTS_DIR = "parts"
      PART_NAME = /\Aparts_\d{4}\.jsonl\z/
      QID = /\AQ\d+\z/
      LINES_PER_PASSAGE = 20
      # const: politeness pause between ranged GETs (HF bulk files ask for
      # none), not a corpus claim
      DELAY = 0.5
      # const: a redirect hop's own body streams through the sink before the
      # artifact's; the guard only stops a server that ignores the range
      RANGE_SLACK = 65_536
      HEAD_BYTES = 8192
      PROGRESS_STEP = 256 * 1024 * 1024

      TEXT_NOTE = "Uncorrected HTR (Kraken, CATMuS models; YOLOv11 + SegmOnto layout) of the holding " \
                  "library's IIIF images, as CoMMA publishes it: raw and unnormalized, abbreviation marks and " \
                  "MUFI characters as recognized; mean character error rate 9.7% (LREC 2026). Passages are " \
                  "blocks of 20 recognized lines; the margins follow the main text."

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "CoMMA — HTR of medieval Latin and Old French manuscripts (declared sample)",
        license: "CC BY 4.0 (the dataset card, verbatim: \"License: CC-BY 4.0\"; card YAML " \
                 "license: cc-by-4.0). The manuscripts themselves are medieval, public domain; the text " \
                 "is uncorrected machine transcription, not an edition",
        license_class: "attribution",
        upstream_url: "https://huggingface.co/datasets/#{REPO}",
        parser_family: "comma-jsonl",
        credit: "CoMMA, curated by Thibault Clérice (Inria; COLaF; BnF DataLab ParamHTRs), " \
                "huggingface.co/datasets/comma-project/comma-jsonl — images and records from the holding " \
                "libraries via Biblissima+, Gallica (BnF), the IRHT's BVMM, e-codices and others"
      )

      Row = Data.define(:id, :part, :offset, :bytes, :language)

      # The tracked selection: +scope+ "sample" (the listed rows) or "all".
      Selection = Data.define(:scope, :rows) do
        def self.load(path)
          config = YAML.safe_load(SourceRead.utf8_file(path, label: "comma selection")) || {}
          scope = config["scope"]
          raise ValidationError, "#{path}: scope must be sample or all, got #{scope.inspect}" unless
            %w[sample all].include?(scope)

          rows = scope == "sample" ? read_rows(File.join(File.dirname(path), config.fetch("sample")), path) : []
          new(scope: scope, rows: rows)
        rescue KeyError, Psych::Exception, Errno::ENOENT, ParseError => e
          raise ValidationError, "#{path}: unreadable selection (#{e.message})"
        end

        def self.read_rows(tsv, path)
          rows = SourceRead.utf8_file(tsv, label: "comma sample").lines(chomp: true).reject do |line|
            line.start_with?("#", "biblissima_id\t") || line.strip.empty?
          end
          rows = rows.map { |line| row(line.split("\t"), path) }
          raise ValidationError, "#{path}: the sample names a manuscript twice" unless
            rows.map(&:id).uniq.size == rows.size

          rows
        end

        def self.row(cells, path)
          id, part, offset, bytes, language = cells
          unless id.to_s.match?(QID) && part.to_s.match?(PART_NAME) && offset.to_s.match?(/\A\d+\z/) &&
                 bytes.to_s.match?(/\A[1-9]\d*\z/)
            raise ValidationError, "#{path}: malformed sample row #{cells.join(' | ')}"
          end

          Row.new(id: id, part: part, offset: Integer(offset, 10), bytes: Integer(bytes, 10), language: language)
        end

        def to_h = { "scope" => scope, "rows" => rows.map { |row| row.to_h.transform_keys(&:to_s) } }

        def self.from_h(hash)
          new(scope: hash.fetch("scope"),
              rows: hash.fetch("rows").map { |row| Row.new(**row.transform_keys(&:to_sym)) })
        end
      end

      def self.manifest = MANIFEST

      # Each parse reads its own byte ranges — no state crosses refs.
      def self.parallel_parse? = true

      def self.materialized_paths = [CARD_TARGET, SELECTION_FILE, SAMPLE_DIR, PARTS_DIR]

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(
          label: "CoMMA dataset API", zip_url: API_URL, metadata_url: nil, state_subdir: "", liveness_only: true
        )]
      end

      FRENCH = %w[fre fra].freeze
      TEXT_CLASS = /\A(?:Truly|Massively) (Latin|French)\z/

      # The document language (class comment, Axes). +envelope+ is
      # [not_before, not_after] (either may be nil).
      def self.language_for(row, envelope)
        codes = Array(row["language_normalized"])
        text_class = row["language_categorized"].to_s[TEXT_CLASS, 1]
        code = if codes.size == 1 then codes.first
               elsif text_class then { "Latin" => "lat", "French" => "fre" }.fetch(text_class)
               else codes.include?("lat") ? "lat" : codes.first
               end
        return french(envelope) if FRENCH.include?(code)

        code.to_s.match?(/\A[a-z]{3}\z/) ? code : "und"
      end

      # fro closing by 1330, frm inside [1330, 1600], an envelope straddling
      # 1330 (or undated) the ancestor fro; one opening after 1600 (none in
      # a corpus that closes at 1600) the bare fra. The seams are the
      # registry's bands (nabu-lects fro [842, 1330], frm [1330, 1600]).
      MIDDLE_FRENCH_FROM = 1330
      FRENCH_FROM = 1600

      def self.french(envelope)
        not_before, not_after = envelope
        not_after ||= not_before
        return "fro" if not_before.nil? || not_after <= MIDDLE_FRENCH_FROM
        return "frm" if not_before >= MIDDLE_FRENCH_FROM && not_after <= FRENCH_FROM

        not_before < MIDDLE_FRENCH_FROM ? "fro" : "fra"
      end

      # [holding place, holding library] from the shelfmark's head ("City.
      # Library, …"); a head without "City. " is the library alone.
      def self.holding(shelfmark)
        head = shelfmark.to_s.split(",", 2).first.to_s.strip
        return [nil, nil] if head.empty?

        place, library = head.split(". ", 2)
        library ? [place, library] : [nil, place]
      end

      def initialize(selection: SELECTION_PATH, delay: DELAY, http: Nabu::ZipFetch.default_http,
                     sleeper: ->(seconds) { sleep(seconds) })
        super()
        @selection_path = selection
        @delay = delay
        @http = http
        @sleeper = sleeper
      end

      # -- fetch -------------------------------------------------------------

      # The card, then the scope's rows (sample: one ranged GET per listed
      # manuscript not yet held; all: every part not yet held, whole), then
      # the vendored selection LAST (discovery acts on what was fetched).
      # +force+ is part of the fetch interface; nothing held is re-fetched.
      def fetch(workdir, progress: nil, force: false) # rubocop:disable Lint/UnusedMethodArgument
        FileUtils.mkdir_p(workdir)
        @census = nil
        selection = Selection.load(@selection_path)
        notes = [revision_drift]
        body, = get(format(RESOLVE_URL, CARD_FILE))
        atomic_write(File.join(workdir, CARD_TARGET), body)
        notes << (if selection.scope == "sample"
                    fetch_sample!(workdir, selection,
                                  progress)
                  else
                    fetch_parts!(workdir, progress)
                  end)
        atomic_write(File.join(workdir, SELECTION_FILE), "#{JSON.pretty_generate(selection.to_h)}\n")
        Nabu::FetchReport.new(sha: fetch_sha(workdir), fetched_at: Time.now, notes: notes.compact.join("; "))
      end

      # -- discover ----------------------------------------------------------

      # One ref per held manuscript: the sample in its listed order; the all
      # scope in part then offset order of each manuscript's first line.
      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        census(workdir)[:refs].each(&block)
      end

      # Sample scope: a selected manuscript not held is unrecognized. All
      # scope: a line with no token skips by rule; an indexed part whose
      # stamp is not this revision's is unrecognized.
      def discovery_skips(workdir)
        found = census(workdir)
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: found[:skipped], unrecognized: found[:unrecognized],
                                          notes: found[:notes])
      end

      # -- parse -------------------------------------------------------------

      def parse(document_ref)
        qid = document_ref.id.delete_prefix(URN_PREFIX)
        pieces = document_ref.metadata.fetch("pieces")
        rows = pieces.map { |piece| read_row(piece, qid) }
        first = rows.first
        envelope = envelope(first)
        language = self.class.language_for(first, envelope)
        document = Nabu::Document.new(
          urn: document_ref.id, language: language, title: text(first["shelfmark"]),
          canonical_path: document_ref.path, metadata: metadata(rows, pieces, envelope)
        )
        rows.each_with_index do |row, i|
          prefix = i.zero? ? "" : "d#{i + 1}."
          append_blocks(document, row["text"], prefix: prefix, language: language)
          append_blocks(document, row["margins"], prefix: "#{prefix}m", language: language, zone: "margin")
        end
        raise ParseError, "#{document_ref.path}: no line carries text" if document.empty?

        document
      rescue Nabu::ValidationError, KeyError, JSON::ParserError => e
        raise ParseError, "#{document_ref.path}: #{e.message}"
      end

      private

      # -- fetch internals ---------------------------------------------------

      def revision_drift
        body, = get(API_URL)
        main = JSON.parse(body)["sha"]
        return nil if main == REVISION

        "upstream main is now #{main}; the source stays pinned to #{REVISION} (re-census before re-pinning)"
      rescue JSON::ParserError
        nil
      end

      def fetch_sample!(workdir, selection, progress)
        fetched = 0
        bytes = 0
        held = 0
        selection.rows.each_with_index do |row, i|
          if sample_held?(workdir, row)
            held += 1
            next
          end
          @sleeper.call(@delay) if fetched.positive? && @delay.positive?
          fetch_row!(workdir, row)
          fetched += 1
          bytes += row.bytes
          progress&.call("comma: #{i + 1}/#{selection.rows.size} #{row.id} (#{row.bytes} bytes)\n")
        end
        "sample: #{selection.rows.size} selected, #{fetched} fetched (#{delimit(bytes)} bytes), #{held} already held"
      end

      def sample_path(workdir, id) = File.join(workdir, SAMPLE_DIR, "#{id}.jsonl")

      def sample_held?(workdir, row)
        path = sample_path(workdir, row.id)
        File.file?(path) && File.size(path) == row.bytes
      end

      # Exactly the row's line, by one ranged GET; verified before it lands.
      def fetch_row!(workdir, row)
        buffer = +""
        limit = row.bytes + RANGE_SLACK
        sink = lambda do
          buffer.clear
          proc do |chunk, _received|
            buffer << chunk.b
            raise FetchError, "#{SLUG}: #{row.part} answered more than the range asked" if buffer.bytesize > limit
          end
        end
        range = { "Range" => "bytes=#{row.offset}-#{row.offset + row.bytes - 1}" }
        response, = RedirectFollow.get(format(RESOLVE_URL, row.part), http: @http, error: FetchError,
                                                                      headers: headers.merge(range), accept: [206],
                                                                      stream: sink)
        buffer = response.body.to_s.b if buffer.empty?
        verify_line!(row, buffer)
        atomic_write(sample_path(workdir, row.id), buffer)
      end

      def verify_line!(row, bytes)
        where = "#{row.part}@#{row.offset}+#{row.bytes}"
        line = SourceRead.utf8(bytes, label: "#{SLUG}: #{where}")
        head = line[0, HEAD_BYTES]
        unless bytes.bytesize == row.bytes && bytes.end_with?("\n") && head_qid(head) == row.id
          raise FetchError, "#{SLUG}: #{where} is not the line of #{row.id} (got #{bytes.bytesize} bytes, " \
                            "head #{head_qid(head).inspect}) — a wrong offset, or the pin moved; nothing kept"
        end
        JSON.parse(line)
      rescue ParseError => e
        raise FetchError, "#{e.message}; nothing kept"
      rescue JSON::ParserError => e
        raise FetchError, "#{SLUG}: #{where} is not one JSON line (#{e.message}); nothing kept"
      end

      def head_qid(head) = head[%r{\A\{"biblissima_id": "[^"]*/(Q\d+)"}, 1]

      # The all scope: every listed part not yet held, streamed whole,
      # pinned, indexed; the stamp last (the held marker).
      def fetch_parts!(workdir, progress)
        listing = fetch_tree
        fetched = 0
        listing.each do |name, entry|
          next if part_held?(workdir, name)

          download_part!(workdir, name, entry, progress)
          fetched += 1
        end
        "all: #{listing.size} part(s) listed, #{fetched} fetched, #{listing.size - fetched} already held"
      end

      def part_path(workdir, name) = File.join(workdir, PARTS_DIR, name)
      def index_path(workdir, name) = File.join(workdir, PARTS_DIR, name.sub(/\.jsonl\z/, ".index.tsv"))
      def stamp_path(workdir, name) = File.join(workdir, PARTS_DIR, name.sub(/\.jsonl\z/, ".json"))

      def part_held?(workdir, name)
        stamp = read_json(stamp_path(workdir, name))
        !stamp.nil? && stamp["revision"] == REVISION && File.file?(index_path(workdir, name)) &&
          File.file?(part_path(workdir, name))
      end

      def fetch_tree
        body, = get(TREE_URL)
        parts = JSON.parse(body).filter_map do |entry|
          next unless entry["path"].to_s.match?(PART_NAME)

          sha = entry.dig("lfs", "oid") or raise FetchError, "#{SLUG}: #{entry['path']} carries no LFS sha256"
          [entry["path"], { "size" => entry.dig("lfs", "size") || entry["size"], "sha256" => sha }]
        end
        raise FetchError, "#{SLUG}: the revision lists no JSONL parts" if parts.empty?

        parts.sort.to_h
      rescue JSON::ParserError => e
        raise FetchError, "#{SLUG}: the tree listing is not JSON (#{e.message})"
      end

      def download_part!(workdir, name, entry, progress)
        path = part_path(workdir, name)
        staged = "#{path}.part"
        FileUtils.mkdir_p(File.dirname(path))
        sha = stream_to(format(RESOLVE_URL, name), staged, name, entry["size"], progress)
        unless sha == entry["sha256"]
          raise FetchError, "#{SLUG}: #{name} misses its sha256 pin (the revision's LFS oid #{entry['sha256']}, " \
                            "got #{sha}); nothing of the part was kept"
        end
        File.rename(staged, path)
        rows = write_index!(workdir, name)
        atomic_write(stamp_path(workdir, name), "#{JSON.pretty_generate(
          'revision' => REVISION, 'path' => name, 'sha256' => sha, 'bytes' => entry['size'], 'rows' => rows
        )}\n")
      ensure
        FileUtils.rm_f(staged) if staged
      end

      def stream_to(url, path, name, size, progress)
        digest = Digest::SHA256.new
        received = 0
        reported = 0
        file = File.new(path, "wb") # a write handle — the belt governs reads
        begin
          sink = lambda do
            file.truncate(0)
            file.rewind
            digest.reset
            received = 0
            proc do |chunk, _|
              file.write(chunk)
              digest << chunk
              received += chunk.bytesize
              next unless progress && received - reported >= PROGRESS_STEP

              reported = received
              progress.call("comma: #{name} #{delimit(received)} of #{delimit(size.to_i)} bytes\n")
            end
          end
          response, = RedirectFollow.get(url, http: @http, error: FetchError, headers: headers, stream: sink)
          if file.pos.zero? && !(fallback = response.body.to_s.b).empty?
            file.write(fallback)
            digest << fallback
          end
        ensure
          file.close
        end
        digest.hexdigest
      end

      # One index row per line: offset, bytes, biblissima Q-id, tokens —
      # read from the line's head (the metadata precede the text).
      def write_index!(workdir, name)
        offset = 0
        index = []
        SourceRead.utf8_lines(part_path(workdir, name), label: "#{SLUG} part") do |line|
          head = line[0, HEAD_BYTES]
          qid = head_qid(head) or raise FetchError, "#{SLUG}: #{name}@#{offset} opens no biblissima_id"
          index << "#{offset}\t#{line.bytesize}\t#{qid}\t#{head[/"tokens": (\d+)/, 1] || 0}\n"
          offset += line.bytesize
        end
        atomic_write(index_path(workdir, name), index.join)
        index.size
      end

      def fetch_sha(workdir)
        held = Dir.glob("{#{SAMPLE_DIR}/*.jsonl,#{PARTS_DIR}/*.json}", base: workdir).sort.map do |rel|
          "#{rel}\t#{File.size(File.join(workdir, rel))}"
        end
        selection = SourceRead.utf8_file(File.join(workdir, SELECTION_FILE), label: "#{SLUG} selection")
        Digest::SHA256.hexdigest([REVISION, selection, *held].join("\n"))
      end

      # -- discovery internals -----------------------------------------------

      def census(workdir)
        @census ||= {}
        @census[workdir] ||= begin
          vendored = read_json(File.join(workdir, SELECTION_FILE))
          if vendored.nil? then { refs: [], skipped: 0, unrecognized: 0, notes: [] }
          else
            selection = Selection.from_h(vendored)
            selection.scope == "sample" ? sample_census(workdir, selection) : parts_census(workdir)
          end
        end
      end

      def sample_census(workdir, selection)
        refs = []
        notes = []
        selection.rows.each do |row|
          path = sample_path(workdir, row.id)
          unless sample_held?(workdir, row)
            notes << "#{SAMPLE_DIR}/#{row.id}.jsonl: selected, not held"
            next
          end
          refs << ref(row.id, [{ "path" => File.expand_path(path), "offset" => 0, "bytes" => row.bytes,
                                 "part" => row.part, "upstream_offset" => row.offset }])
        end
        { refs: refs, skipped: 0, unrecognized: notes.size, notes: notes }
      end

      def parts_census(workdir)
        groups = {}
        empty = 0
        stale = []
        Dir.glob("*.index.tsv", base: File.join(workdir, PARTS_DIR)).sort.each do |index|
          name = index.sub(/\.index\.tsv\z/, ".jsonl")
          unless part_held?(workdir, name)
            stale << "#{PARTS_DIR}/#{name}: indexed but not held at #{REVISION[0, 8]}"
            next
          end
          empty += group_part!(groups, workdir, name)
        end
        notes = (empty.positive? ? ["#{empty} line(s): no recognized token"] : []) + stale
        { refs: groups.map { |qid, pieces| ref(qid, pieces) }, skipped: empty, unrecognized: stale.size, notes: notes }
      end

      # Add one held part's indexed lines to +groups+ (Q-id => pieces);
      # returns the count of token-less lines it skipped.
      def group_part!(groups, workdir, name)
        path = File.expand_path(part_path(workdir, name))
        empty = 0
        SourceRead.utf8_lines(index_path(workdir, name), label: "#{SLUG} index") do |raw|
          line = raw.chomp
          offset, bytes, qid, tokens = line.split("\t")
          if tokens.to_i.zero?
            empty += 1
            next
          end
          (groups[qid] ||= []) << { "path" => path, "offset" => Integer(offset, 10), "bytes" => Integer(bytes, 10),
                                    "part" => name, "upstream_offset" => Integer(offset, 10) }
        end
        empty
      end

      def ref(qid, pieces)
        Nabu::DocumentRef.new(source_id: SLUG, id: "#{URN_PREFIX}#{qid}", path: pieces.first["path"],
                              metadata: { "pieces" => pieces })
      end

      # -- parse internals ---------------------------------------------------

      def read_row(piece, qid)
        raw = SourceRead.binary_file(piece.fetch("path")) do |io|
          SourceRead.utf8_at(io, offset: piece.fetch("offset"), length: piece.fetch("bytes"), label: "#{SLUG} line")
        end
        row = JSON.parse(raw)
        got = row["biblissima_id"].to_s[/(Q\d+)\z/, 1]
        unless got == qid
          raise ParseError,
                "#{piece['path']}@#{piece['offset']}: the line is #{got.inspect}, not #{qid}"
        end

        row
      rescue Errno::ENOENT => e
        raise ParseError, "#{SLUG}: #{e.message}"
      end

      def envelope(row) = [year(row["notBefore"]), year(row["notAfter"])]

      def year(value)
        case value
        when Integer then value
        when Float then value.finite? && value == value.floor ? value.to_i : nil
        end
      end

      def metadata(rows, pieces, envelope)
        first = rows.first
        place, library = self.class.holding(first["shelfmark"])
        manifests = rows.map { |row| row["iiif_manifest"] }.compact.uniq
        {
          "text_nature" => "machine-htr", "text_note" => TEXT_NOTE,
          "biblissima_id" => first["biblissima_id"], "iiif_manifest" => manifests.first,
          "iiif_manifests" => (manifests if manifests.size > 1),
          "shelfmark" => text(first["shelfmark"]),
          "holding_place" => text(place), "holding_library" => text(library),
          "date" => date(first, envelope),
          "language_source" => first["language_source"], "language_normalized" => first["language_normalized"],
          "language_categorized" => first["language_categorized"],
          "tokens" => first["tokens"], "lines" => first["lines"], "pages" => first["pages"],
          "margin_lines" => (first["margins"].to_s.empty? ? 0 : first["margins"].count("\n") + 1),
          "hf_part" => pieces.first["part"], "hf_offset" => pieces.first["upstream_offset"],
          "digitizations" => (rows.size if rows.size > 1)
        }.compact
      end

      def date(row, envelope)
        not_before, not_after = envelope
        return nil if not_before.nil? && not_after.nil?

        { "not_before" => not_before, "not_after" => not_after,
          "raw" => "notBefore #{row['notBefore'].inspect}, notAfter #{row['notAfter'].inspect}" }.compact
      end

      def append_blocks(document, body, prefix:, language:, zone: nil)
        return if body.to_s.empty?

        body.split("\n", -1).each_slice(LINES_PER_PASSAGE).with_index do |lines, k|
          block = lines.map(&:rstrip).drop_while(&:empty?).reverse.drop_while(&:empty?).reverse.join("\n")
          next if block.strip.empty?

          first = (k * LINES_PER_PASSAGE) + 1
          annotations = { "zone" => zone, "lines" => "#{first}-#{first + lines.size - 1}" }.compact
          document << Nabu::Passage.new(urn: "#{document.urn}:#{prefix}#{k + 1}", language: language,
                                        text: Normalize.nfc(block), sequence: document.size,
                                        annotations: annotations)
        end
      end

      # A string, NFC and stripped; nil if blank.
      def text(value)
        return nil unless value.is_a?(String)

        stripped = value.strip
        stripped.empty? ? nil : Normalize.nfc(stripped)
      end

      def read_json(path)
        File.file?(path) ? JSON.parse(SourceRead.utf8_file(path, label: "#{SLUG} json")) : nil
      rescue JSON::ParserError, ParseError
        nil
      end

      def delimit(number) = number.to_s.reverse.scan(/\d{1,3}/).join(",").reverse

      def atomic_write(path, body)
        FileUtils.mkdir_p(File.dirname(path))
        File.binwrite("#{path}.tmp", body)
        File.rename("#{path}.tmp", path)
      end

      def get(url)
        response, = RedirectFollow.get(url, http: @http, error: FetchError, headers: headers)
        [response.body.to_s.dup.force_encoding(Encoding::UTF_8), response.headers]
      end

      def headers = { "User-Agent" => HfRowsFetch::USER_AGENT }
    end
  end
end
