# frozen_string_literal: true

require "fileutils"
require "json"
require "zlib"

require_relative "../fetch/file_fetch"

module Nabu
  module Adapters
    # MITRA-parallel (Dharmamitra; Sebastian Nehrdich, Kurt Keutzer et
    # al.): the sentence-aligned Sanskrit–Tibetan, Sanskrit–Chinese and
    # Tibetan–Chinese corpus of classical Buddhist literature, release v3
    # (October 2026) — 1,690,655 aligned "beads" over 8,086 work pairs,
    # mined by embedding span-mining, re-aligned with vecalign and checked
    # pair by pair by a trained post-corrector (v3/README.md). The texts
    # are DharmaNexus's: Sanskrit e-texts (GRETIL-derived file ids), the
    # Derge Kangyur/Tengyur in Wylie (Tōhoku numbers) and the Taishō canon
    # (CBETA, file = text + fascicle).
    #
    # == The delivery (census of the three fetched files, 2026-12-23)
    #
    # v3/ serves SIX gzipped NDJSON files, one per direction; each pair
    # of directions holds the same beads with root and parallel swapped
    # (sa-bo = bo-sa …, build_stats.json counts them alike). The adapter
    # fetches the three root-first files and skips the three swapped ones
    # by rule (one pinned specimen in the fixtures):
    #
    #   sa-bo  625,148 records, 1,726 work pairs (73,323,719 B gz)
    #   sa-zh  355,738 records, 2,101 work pairs (45,518,571 B gz)
    #   bo-zh  709,769 records, 4,259 work pairs (87,624,181 B gz)
    #   total 1,690,655 records / 8,086 work pairs — upstream's own count
    #   (v3/README.md table, "total (one direction each)"), exactly.
    #
    # Measured dry run of the whole corpus (2026-12-23): 16,172 documents
    # (6,360 lzh, 5,985 xct, 3,827 san) / 3,381,310 passages, 0 parse
    # errors, 0 unrecognized lines.
    #
    # Grains: the record (one bead — one or more consecutive root
    # segments aligned to one or more consecutive parallel segments) is a
    # PASSAGE; the work pair (the record's `filename` = the root text's
    # file × the first parallel segment's file) is the DOCUMENT; the
    # direction file is the delivery unit. v1/ (TSV per pair) and v2/ are
    # superseded releases, v2/evaluation and v1/eval third-party
    # benchmarks — never fetched.
    #
    # Upstream interleaves: the files hold 568 more runs of lines than
    # pairs (25 sa-bo, 135 sa-zh, 408 bo-zh), so a ref carries every
    # [offset, length] run of its pair and parse reads them in file order.
    # 229 beads cross a file boundary on one side (a fascicle or volume
    # break: 71 sa-zh, 4 sa-bo, 152 bo-zh on the parallel side, 2 bo-zh on
    # the root side); the pair is keyed by the FIRST parallel file, the
    # root file is upstream's `filename`, and every segment id rides the
    # passage annotations.
    #
    # == Identity (the sibling mold of classical-modern / aranese)
    #
    #   root document     urn:nabu:mitra-parallel:<root file>:<parallel file>:<direction>
    #   parallel sibling  <root document urn>-lzh | -xct
    #   passage           <document urn>:<bead number in file order, from 1>
    #
    # Both sides number their beads alike, so `show --parallel` pairs them
    # bead for bead (Query::Parallel; the registry row declares the two
    # tails). The direction closes the work urn because file ids carry
    # hyphens (BO_K01_D0001 and BO_K01_D0001-2 are both files): a tail can
    # only follow the direction token, never a file id. File ids stay
    # verbatim, NFC (ten Sanskrit ids carry IAST: SA_K12_Āgama_…). A root
    # text aligned with several partners is held once per pair — the
    # corpus's own grain.
    #
    # == Languages and text
    #
    # sa → san (IAST), bo → xct (Classical Tibetan in Wylie; the derge
    # precedent), zh → lzh (the cbeta precedent). The passage text is
    # upstream's root_string / par_string (the segments joined by a
    # space); annotations carry the segment ids and the bead's score (the
    # density of its aligned stretch, 0.5–1). Upstream carries no title,
    # date or place: titles are built from the file ids, the canon
    # identifiers mined from them — Taishō volume/number/fascicle (+ the
    # CBETA work id, the join key onto the held cbeta source), Tōhoku
    # number and part for Derge files, the BDRC id for the T17 files, and
    # DharmaNexus's collection code for all.
    #
    # == Reference edges
    #
    # Each document relates (metadata "related", the links journal) to the
    # held edition of its OWN side's text: a Taishō file to the CBETA work
    # (urn:nabu:cbeta:T18n0885 — fascicle dropped, CBETA's grain is the
    # work), a Tōhoku file to the Derge Kangyur (Toh 1–1108) or Tengyur
    # (Toh 1109–4464) text by its base number (urn:nabu:derge-kangyur:toh7a
    # — a MITRA "-2" suffix is a file split of the same text, not the
    # Esukhia sub-text index). Sanskrit (GRETIL-derived) and BDRC files
    # get no edge. A target the library does not hold stays a stable,
    # honestly unresolved edge.
    #
    # Upstream carries no title or date. Real titles and dates exist in
    # DharmaNexus's own catalogues (ZH_files.json and SA_files.json in the
    # dharmanexus-chinese / -sanskrit repositories: displayName, Taishō
    # byline, not_before / not_after); no public Tibetan catalogue was
    # found. Reading them is a second fetched asset, not parse-time work
    # on this one — until then the titles are built from the file ids and
    # the date reaches a reader through the CBETA edge.
    #
    # == License
    #
    # CC BY-NC-SA 4.0 — the repository's LICENSE (added 2026-12-19) and
    # README: "MITRA-parallel is licensed under CC BY-NC-SA 4.0. Commercial
    # use is not permitted." → class nc.
    #
    # == fetch / sync policy
    #
    # Three FileFetch downloads in stream mode from raw.githubusercontent
    # at the pinned commit (immutable bytes), each sha256-pinned and
    # verified before any tree mutation; then each is gunzipped into
    # ndjson/<direction>.ndjson (a declared materialization, ~1.6 GB) so
    # discover can record byte runs and parse can read one pair without
    # re-inflating the file. A new release is an owner re-pin.
    class MitraParallel < Nabu::Adapter
      REPO_URL = "https://github.com/dharmamitra/mitra-parallel"
      # main at the 2026-12-19 licence commit ("v1/README: simplify License section").
      COMMIT = "66a91947dab5c0fa9888c0301e600fa37b3d0214"

      DIRECTIONS = %w[bo-zh sa-bo sa-zh].freeze
      REVERSE_DIRECTIONS = %w[bo-sa zh-bo zh-sa].freeze
      NDJSON_DIR = "ndjson"

      # sha256 of each v3 file at COMMIT (census download 2026-12-23).
      PINS = {
        "bo-zh" => "078b7fdaac04a580fbf7a5c8d68e4c18548ac0e17384c901769a1e335c5bb065",
        "sa-bo" => "0038626ff5867500f8c92c196a040dddf9999de3438359e98d92267ed73ed52c",
        "sa-zh" => "423660dc94e389c947cf3df2b8706d20a1e437ed0caf6610e29563826f386235"
      }.freeze

      LANGUAGES = { "sa" => "san", "bo" => "xct", "zh" => "lzh" }.freeze
      LANGUAGE_NAMES = { "sa" => "Sanskrit", "bo" => "Tibetan", "zh" => "Chinese" }.freeze

      URN_PREFIX = "urn:nabu:mitra-parallel:"

      # The two keys discover reads off each line without a JSON parse;
      # parse checks them against the whole record.
      FILENAME_KEY = /"filename": "([^"]+)"/
      PAR_FILE_KEY = /"par_segnr": \["([^":]+):/

      FILE_ID = /\A(?<lang>SA|BO|ZH)_(?<collection>[KT]\d\d)_(?<rest>.+)\z/
      TAISHO = /\AT(?<volume>\d\d)_(?<number>\d{4}[A-Za-z]?)_(?<fascicle>\d{2,3}[a-z]?)\z/
      TOHOKU = /\AD(?<number>\d{4}[A-Z]?)(?:-(?<part>\d+))?\z/
      # The Derge Kangyur runs Toh 1–1108; the Tengyur follows from 1109.
      LAST_KANGYUR_TOHOKU = 1108

      MANIFEST = Nabu::SourceManifest.new(
        id: "mitra-parallel",
        name: "MITRA-parallel — Sanskrit–Tibetan–Chinese aligned Buddhist corpus (Dharmamitra, v3)",
        license: "CC BY-NC-SA 4.0 — the repository's LICENSE and README (2026-12-19): \"MITRA-parallel is " \
                 "licensed under CC BY-NC-SA 4.0. Commercial use is not permitted.\" Credit: the " \
                 "Dharmamitra project (Sebastian Nehrdich, Kurt Keutzer et al.), github.com/dharmamitra/" \
                 "mitra-parallel, release v3; the aligned texts are DharmaNexus's (GRETIL-derived Sanskrit, " \
                 "the Derge Kangyur/Tengyur, the CBETA Taishō). Alignments are machine-mined and " \
                 "machine-checked, never hand-verified",
        license_class: "nc",
        upstream_url: REPO_URL,
        parser_family: "mitra-ndjson"
      )

      def self.manifest
        MANIFEST
      end

      def self.materialized_paths = [NDJSON_DIR]

      # Parse reads only its ref's byte runs (audited: no cross-ref state).
      def self.parallel_parse? = true

      # Each side's `related` urn (its held CBETA or Derge document) rides
      # the links journal through the default manifest-related producer.
      def self.reference_edges? = true

      def self.remote_probe_strategy = :http_zip

      def self.file_url(direction)
        "https://raw.githubusercontent.com/dharmamitra/mitra-parallel/#{COMMIT}/v3/#{direction}_matches.ndjson.gz"
      end

      def self.gz_relpath(direction) = File.join(direction, "#{direction}_matches.ndjson.gz")

      def self.http_probe_targets
        DIRECTIONS.map do |direction|
          Nabu::Adapter::HttpProbeTarget.new(
            label: "#{direction}_matches.ndjson.gz", zip_url: file_url(direction), metadata_url: nil,
            state_subdir: direction, state_file: FileFetch::STATE_FILE
          )
        end
      end

      # Gunzip every fetched direction file into ndjson/<direction>.ndjson
      # (through a temp name, so a killed run never leaves a short file
      # under the final name). Fetch's last step; the tests call it on the
      # copied fixture tree.
      def self.materialize!(workdir)
        DIRECTIONS.each do |direction|
          gz = File.join(workdir, gz_relpath(direction))
          next unless File.file?(gz)

          target = File.join(workdir, NDJSON_DIR, "#{direction}.ndjson")
          FileUtils.mkdir_p(File.dirname(target))
          partial = "#{target}.partial"
          SourceRead.binary_file(gz) do |io|
            reader = Zlib::GzipReader.new(io)
            IO.copy_stream(reader, partial)
            reader.finish
          end
          FileUtils.mv(partial, target)
        end
      end

      # The sha keyword exists for the WebMock'd fetch tests; real syncs
      # keep the frozen pins.
      def initialize(pins: PINS)
        super()
        @pins = pins
      end

      # One ref per work pair and side, sorted by urn; each ref carries
      # its pair's byte runs. A workdir without the gunzipped files yields
      # nothing (the day-one pre-fetch state).
      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        refs = []
        each_direction(workdir) do |direction, path|
          walk(path) do |key, ranges|
            refs.concat(pair_refs(direction, path, key, ranges)) unless key.is_a?(Integer)
          end
        end
        refs.sort_by(&:id).each(&block)
      end

      # The swapped-direction files (present only if placed by hand — fetch
      # never takes them) are skipped by rule; a line without the two keys
      # is unrecognized.
      def discovery_skips(workdir)
        reverse = REVERSE_DIRECTIONS.map { |direction| self.class.gz_relpath(direction) }
                                    .select { |rel| File.file?(File.join(workdir, rel)) }
        notes = reverse.map do |rel|
          "#{rel}: the reverse-direction duplicate (the same beads, root and parallel swapped)"
        end
        unrecognized = []
        each_direction(workdir) do |direction, path|
          walk(path) do |key, _ranges|
            next unless key.is_a?(Integer)

            unrecognized << "#{NDJSON_DIR}/#{direction}.ndjson line #{key}: no filename / par_segnr"
          end
        end
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: reverse.size, unrecognized: unrecognized.size,
                                          notes: notes + unrecognized)
      end

      def parse(document_ref)
        meta = document_ref.metadata
        side = meta.fetch("side")
        root_code, par_code = meta.fetch("direction").split("-")
        code = side == "root" ? root_code : par_code
        language = LANGUAGES.fetch(code)
        document = Nabu::Document.new(
          urn: document_ref.id, language: language, title: title(meta, side),
          canonical_path: document_ref.path, metadata: document_metadata(meta)
        )
        each_record(document_ref) do |record, index|
          document << passage(document_ref.id, record, side, language, index)
        end
        document
      rescue JSON::ParserError, Nabu::ValidationError, KeyError => e
        raise Nabu::ParseError, "mitra-parallel: #{document_ref.id}: #{e.message}"
      end

      # Stream the three pinned files (sha256 verified before any tree
      # mutation), then gunzip each beside itself.
      def fetch(workdir, progress: nil, force: false)
        fetches = DIRECTIONS.map do |direction|
          FileFetch.new(url: self.class.file_url(direction), dir: File.join(workdir, direction),
                        filename: File.basename(self.class.gz_relpath(direction)),
                        attic_dir: File.join(workdir, ATTIC_DIRNAME, direction), progress: progress, stream: true)
        end
        begin
          fetches.each(&:prepare!)
          DIRECTIONS.zip(fetches).each { |direction, fetch| verify_pin!(direction, fetch) }
          guard_mass_deletion!(workdir, fetches.flat_map(&:doomed_paths), force: force)
          fetches.each(&:complete!)
        ensure
          fetches.each(&:cleanup!)
        end
        progress&.call("Gunzipping the three direction files…\n")
        self.class.materialize!(workdir)
        Nabu::FetchReport.new(sha: COMMIT, fetched_at: Time.now, notes: fetch_notes(fetches))
      rescue FileFetch::Error, Zlib::Error => e
        raise Nabu::FetchError, "mitra-parallel fetch failed into #{workdir}: #{e.message}"
      end

      private

      def each_direction(workdir)
        DIRECTIONS.each do |direction|
          path = File.expand_path(File.join(workdir, NDJSON_DIR, "#{direction}.ndjson"))
          yield direction, path if File.file?(path)
        end
      end

      # Every work pair of one file with its byte runs ([[offset, length]…],
      # adjacent lines merged), in first-appearance order; an unrecognized
      # line yields its 1-based line number instead of a key.
      def walk(path, &)
        pairs = {}
        last = nil
        offset = 0
        SourceRead.binary_file(path) do |io|
          io.each_line.with_index(1) do |line, number|
            key = pair_key(line)
            if key.nil?
              yield number, nil
            else
              runs = (pairs[key] ||= [])
              if key == last
                runs.last[1] += line.bytesize
              else
                runs << [offset, line.bytesize]
              end
            end
            last = key
            offset += line.bytesize
          end
        end
        pairs.each(&)
      end

      # [root file, parallel file] read off the raw line, or nil (keys
      # missing, or bytes that are not UTF-8).
      def pair_key(line)
        root = line[FILENAME_KEY, 1]
        par = line[PAR_FILE_KEY, 1]
        return nil unless root && par

        [root, par].map { |id| Normalize.nfc(SourceRead.utf8(id, label: "mitra-parallel file id")) }
      rescue Nabu::ParseError
        nil
      end

      def pair_refs(direction, path, (root, par), ranges)
        work = "#{URN_PREFIX}#{root}:#{par}:#{direction}"
        tail = "-#{LANGUAGES.fetch(direction.split('-').last)}"
        { "root" => work, "parallel" => "#{work}#{tail}" }.map do |side, urn|
          Nabu::DocumentRef.new(
            source_id: manifest.id, id: urn, path: path,
            metadata: { "direction" => direction, "side" => side, "root_file" => root,
                        "parallel_file" => par, "ranges" => ranges }
          )
        end
      end

      def each_record(document_ref)
        meta = document_ref.metadata
        index = 0
        SourceRead.binary_file(document_ref.path) do |io|
          meta.fetch("ranges").each do |offset, length|
            chunk = SourceRead.utf8_at(io, offset: offset, length: length, label: document_ref.path)
            chunk.each_line do |line|
              record = JSON.parse(line)
              check_pair!(record, meta, document_ref)
              index += 1
              yield record, index
            end
          end
        end
      end

      def check_pair!(record, meta, document_ref)
        root = Normalize.nfc(record.fetch("filename").to_s)
        par = Normalize.nfc(record.fetch("par_segnr").first.to_s.split(":").first.to_s)
        return if root == meta.fetch("root_file") && par == meta.fetch("parallel_file")

        raise Nabu::ParseError, "mitra-parallel: #{document_ref.id}: record #{record['id']} belongs to " \
                                "#{root} × #{par}"
      end

      def passage(urn, record, side, language, index)
        prefix = side == "root" ? "root" : "par"
        Nabu::Passage.new(
          urn: "#{urn}:#{index}", language: language, sequence: index - 1,
          text: Normalize.nfc(record.fetch("#{prefix}_string").strip),
          annotations: { "segments" => record.fetch("#{prefix}_segnr").map { |id| Normalize.nfc(id) },
                         "score" => record.fetch("score") }
        )
      end

      # -- titles and metadata ---------------------------------------------------

      def title(meta, side)
        root_code, par_code = meta.fetch("direction").split("-")
        root = label(meta.fetch("root_file"))
        par = label(meta.fetch("parallel_file"))
        if side == "root"
          "#{root} ∥ #{par} — #{LANGUAGE_NAMES.fetch(root_code)}"
        else
          "#{par} ∥ #{root} — #{LANGUAGE_NAMES.fetch(par_code)}"
        end
      end

      # Taishō / Tōhoku / BDRC labels; a Sanskrit file id stays verbatim.
      def label(file)
        ids = file_ids(file)
        if (taisho = ids["taisho"])
          "Taishō #{taisho.fetch('number').sub(/\A0+/, '')}, fasc. #{taisho.fetch('fascicle')}"
        elsif (tohoku = ids["tohoku"])
          part = tohoku["part"] ? " (part #{tohoku['part']})" : ""
          "Tōhoku #{tohoku.fetch('number')}#{part}"
        elsif ids["bdrc"]
          "BDRC #{ids['bdrc']}"
        else
          file
        end
      end

      def document_metadata(meta)
        side = meta.fetch("side")
        own = side == "root" ? meta.fetch("root_file") : meta.fetch("parallel_file")
        metadata = {
          "direction" => meta.fetch("direction"), "side" => side,
          "root" => file_ids(meta.fetch("root_file")), "parallel" => file_ids(meta.fetch("parallel_file"))
        }
        related = canon_urn(own)
        metadata["related"] = [related] if related
        metadata
      end

      # The held edition of a file's own text (class note "Reference
      # edges"), or nil: a Taishō file → the CBETA work, a Tōhoku file →
      # the Derge Kangyur or Tengyur text by the base number.
      def canon_urn(file)
        ids = file_ids(file)
        if (taisho = ids["taisho"])
          "urn:nabu:cbeta:#{taisho.fetch('cbeta')}"
        elsif (tohoku = ids["tohoku"])
          number = tohoku.fetch("number")
          canon = number.to_i <= LAST_KANGYUR_TOHOKU ? "derge-kangyur" : "derge-tengyur"
          "urn:nabu:#{canon}:toh#{number.downcase}"
        end
      end

      # The canon identifiers a DharmaNexus file id spells (class note).
      def file_ids(file)
        ids = { "file" => file }
        match = FILE_ID.match(file)
        return ids unless match

        ids["collection"] = match[:collection]
        rest = match[:rest]
        case match[:lang]
        when "ZH" then taisho_ids(match[:collection], rest, ids)
        when "BO" then tibetan_ids(rest, ids)
        end
        ids
      end

      def taisho_ids(collection, rest, ids)
        found = TAISHO.match("#{collection}_#{rest}")
        return unless found

        ids["taisho"] = { "volume" => found[:volume], "number" => found[:number], "fascicle" => found[:fascicle],
                          "cbeta" => "T#{found[:volume]}n#{found[:number]}" }
      end

      def tibetan_ids(rest, ids)
        found = TOHOKU.match(rest)
        if found
          ids["tohoku"] = { "number" => found[:number].sub(/\A0+/, ""), "part" => found[:part] }.compact
        else
          ids["bdrc"] = rest
        end
      end

      # -- fetch -------------------------------------------------------------------

      def verify_pin!(direction, fetch)
        return if fetch.not_modified? || fetch.sha == @pins.fetch(direction)

        raise Nabu::FetchError,
              "mitra-parallel: #{direction}_matches.ndjson.gz misses its pin (sha256 #{fetch.sha} vs " \
              "#{@pins.fetch(direction)}) — the URL names commit #{COMMIT}, whose bytes cannot change, so " \
              "this is corruption in transit; a new release is an owner re-pin"
      end

      def fetch_notes(fetches)
        base = fetches.all?(&:not_modified?) ? "not modified (304)" : "v3 at #{COMMIT[0, 7]}: sha256 pins verified"
        [base, attic_notes(fetches.flat_map(&:atticked))].compact.join("; ")
      end
    end
  end
end
