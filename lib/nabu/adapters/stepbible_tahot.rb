# frozen_string_literal: true

require "digest"
require "uri"
require_relative "stepbible_tahot_parser"
require_relative "../fetch/file_fetch"

module Nabu
  module Adapters
    # The TAHOT adapter: the Translators Amalgamated Hebrew Old Testament
    # from STEPBible-Data (github.com/STEPBible/STEPBible-Data, directory
    # "Translators Amalgamated OT+NT"; Tyndale House Cambridge, curated by
    # STEPBible.org) — the Leningrad codex word per row, each word tagged
    # per prefix, root and suffix with disambiguated extended Strong
    # numbers (the BDB-mapped OpenScriptures extension, disambiguated by
    # Tyndale House) and ETCBC morphology, with the Qere/Ketiv, Aleppo,
    # BHS, Ben Chaim and Cairensis differences as variant columns. Gold
    # morphology and lemma per token; the Hebrew half of the repository
    # the held stepbible-tagnt pins, at the same commit.
    #
    # == Delivery grains (enumerated at fixture time)
    #
    # The upstream directory serves TAHOT in four files (Gen-Deu, Jos-Est,
    # Job-Sng, Isa-Mal — split only for GitHub's file-size limit) —
    # ACCEPTED, one document per book; TAGNT (the Greek NT, two files) is
    # the held stepbible-tagnt's; the "OLD format TOTHT" subdirectory (the
    # older tagging of the same text, four files) is superseded by TAHOT.
    # #fetch only ever downloads the four TAHOT files into this source's
    # own tree, so neither rejected grain can appear there; any other .txt
    # is counted unrecognized by discovery_skips.
    #
    # The repository's other files and what happens to them (the packet
    # that built this adapter weighed each):
    # - TBESH / TBESG, the brief lexicons keyed by the same extended Strong
    #   numbers: a dictionary source of their own (stepbible-lexicons).
    # - TIPNR, the proper-name index: not built — every name token here
    #   already carries TIPNR's unique individual id ("name"), and no held
    #   seam reads a person/place register keyed that way; an index of the
    #   names would be its own packet.
    # - TVTMS, the versification tables: not built — TAHOT itself carries
    #   the Hebrew ref beside the English one on every word, which is all
    #   the alignment needs; the hub's numbering remaps are hand-checked
    #   tables, and no held code reads TVTMS's format.
    # - TFLSJ, the formatted LSJ extract: not built — the full LSJ is held
    #   (lexica), so this would be a second copy of the same dictionary.
    # - TTESV (tags over the ESV): excluded — CC BY-NC, and the ESV text
    #   is under copyright.
    #
    # == Identity (FROZEN once used)
    #
    # Document urn = urn:nabu:stepbible-tahot:<OSHB's book stem, downcased>
    # (gen, exod … ps … song … mal) so the Hebrew Bibles share book tails
    # and the alignment map is OSHB's verbatim; passage urn <doc-urn>:<C>.<V>
    # on the Masoretic (Hebrew) verse grid (StepbibleTahotParser). Titles
    # are the English book names (upstream gives none).
    #
    # == Overlap with the held Hebrew Bibles (declared, never deduped)
    #
    # oshb and bhsa hold the same Leningrad codex (WLC); TAHOT's Hebrew was
    # derived from WLC 4.20 via OpenScriptures and corrected towards the
    # codex. It is one text in three editions: declared in
    # config/same_sentence.yml (identity "hebrew-bible") and witnessed in
    # config/alignments.yml beside OSHB and BHSA with their book map. What
    # differs: TAHOT reads the Qere (OSHB/BHSA keep the Ketiv in the text),
    # restores Jos 21:36-37 and Neh 7:67b, and adds the LXX-preserved words
    # BHS reconstructs (type X); its tagging (extended Strongs per element,
    # Tyndale's glosses, the name ids) is what the other two lack.
    #
    # == Reconciliation
    #
    # Upstream advertises no word or verse total for TAHOT. Expected first
    # sync: 39 documents and about 23,213 passages (the WLC verse grid OSHB
    # holds — TAHOT's restored verses fall on verses WLC already numbers),
    # about 306,000 word tokens (OSHB counts 305,507 words on the same
    # division, plus the X words). The dry parse settles both numbers;
    # record them here after the first sync.
    #
    # == License
    #
    # CC BY 4.0 → license_class "attribution": repo README ("STEPBible
    # Data Repository CC BY 4.0") and every file header ("Data created by
    # www.STEPBible.org based on work at Tyndale House Cambridge (CC BY
    # 4.0)"; "Attribute the data to Tyndale House and STEPBible.org, and
    # include a link to STEPBible.github.io/STEPBible-Data as the source of
    # this data"). The header's request "Please do not post copies of this
    # data file elsewhere" is about reposting the FILES — honored: the
    # library serves passages, never the files.
    #
    # == fetch
    #
    # Four FileFetches of the PINNED commit's raw URLs, each into its own
    # subdirectory, all verified BEFORE any tree mutates. The pin is each
    # file's git blob id at the commit (upstream's own tree entry —
    # sha1("blob <size>\0" + body)), so it was read from the tree listing
    # without downloading the files; a 304 keeps the tree that was verified
    # when it was written. Upstream pushes most weeks → sync_policy manual;
    # re-pinning is a deliberate edit here and in stepbible-tagnt.
    class StepbibleTahot < Nabu::Adapter
      REPO_URL = "https://github.com/STEPBible/STEPBible-Data"
      COMMIT = "5de0a47f35f0fc13dfe1430d104e5db8a4285f9c" # master @ 2026-11-02, stepbible-tagnt's pin
      UPSTREAM_DIR = "Translators Amalgamated OT+NT"

      Part = Data.define(:dir, :filename, :blob) do
        def url
          path = [UPSTREAM_DIR, filename].map { |seg| URI.encode_www_form_component(seg).gsub("+", "%20") }
          "https://raw.githubusercontent.com/STEPBible/STEPBible-Data/#{COMMIT}/#{path.join('/')}"
        end
      end

      SUFFIX = " - Translators Amalgamated Hebrew OT - STEPBible.org CC BY.txt"

      # Git blob ids from upstream's tree at COMMIT (sizes 18,190,495 /
      # 24,500,357 / 9,540,663 / 17,977,558 bytes).
      PARTS = [
        Part.new(dir: "Gen-Deu", filename: "TAHOT Gen-Deu#{SUFFIX}", blob: "c691187517bec96b56029fecf136ed33369133ca"),
        Part.new(dir: "Jos-Est", filename: "TAHOT Jos-Est#{SUFFIX}", blob: "0e3bf9b272ce086ee4f30518e08e257255ced550"),
        Part.new(dir: "Job-Sng", filename: "TAHOT Job-Sng#{SUFFIX}", blob: "afcfc456431ab760f239bf77bee6cb9b9892e590"),
        Part.new(dir: "Isa-Mal", filename: "TAHOT Isa-Mal#{SUFFIX}", blob: "745a7241bf5aaf131155e3a6831a827c476eb3ee")
      ].freeze

      ACCEPTED_PREFIX = "TAHOT "

      # Upstream book code => [OSHB's urn tail, English title], canonical order.
      BOOKS = {
        "Gen" => %w[gen Genesis], "Exo" => %w[exod Exodus], "Lev" => %w[lev Leviticus],
        "Num" => %w[num Numbers], "Deu" => %w[deut Deuteronomy], "Jos" => %w[josh Joshua],
        "Jdg" => %w[judg Judges], "Rut" => %w[ruth Ruth], "1Sa" => ["1sam", "1 Samuel"],
        "2Sa" => ["2sam", "2 Samuel"], "1Ki" => ["1kgs", "1 Kings"], "2Ki" => ["2kgs", "2 Kings"],
        "1Ch" => ["1chr", "1 Chronicles"], "2Ch" => ["2chr", "2 Chronicles"], "Ezr" => %w[ezra Ezra],
        "Neh" => %w[neh Nehemiah], "Est" => %w[esth Esther], "Job" => %w[job Job], "Psa" => %w[ps Psalms],
        "Pro" => %w[prov Proverbs], "Ecc" => %w[eccl Ecclesiastes], "Sng" => ["song", "Song of Songs"],
        "Isa" => %w[isa Isaiah], "Jer" => %w[jer Jeremiah], "Lam" => %w[lam Lamentations],
        "Ezk" => %w[ezek Ezekiel], "Dan" => %w[dan Daniel], "Hos" => %w[hos Hosea], "Jol" => %w[joel Joel],
        "Amo" => %w[amos Amos], "Oba" => %w[obad Obadiah], "Jon" => %w[jonah Jonah], "Mic" => %w[mic Micah],
        "Nam" => %w[nah Nahum], "Hab" => %w[hab Habakkuk], "Zep" => %w[zeph Zephaniah],
        "Hag" => %w[hag Haggai], "Zec" => %w[zech Zechariah], "Mal" => %w[mal Malachi]
      }.freeze
      BOOK_ORDER = BOOKS.keys.each_with_index.to_h.freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: "stepbible-tahot",
        name: "TAHOT — Translators Amalgamated Hebrew Old Testament (STEPBible / Tyndale House)",
        license: "CC BY 4.0 (STEPBible-Data README + every file header; credit: Tyndale House Cambridge " \
                 "and STEPBible.org, www.STEPBible.org, data at STEPBible.github.io/STEPBible-Data)",
        license_class: "attribution",
        upstream_url: REPO_URL,
        parser_family: "tahot-tsv"
      )

      def self.manifest
        MANIFEST
      end

      # git's object id of a blob: sha1("blob <bytesize>\0" + body).
      def self.blob_id(body)
        body = body.b
        Digest::SHA1.hexdigest("blob #{body.bytesize}\0".b + body)
      end

      # #parse is pure per ref: it re-reads the one file it names and keeps
      # no state across parses — safe for rebuild's forked workers.
      def self.parallel_parse? = true

      # One HEAD per pinned raw URL (reachability; a commit-pinned body
      # never drifts — drift means the PIN changed locally).
      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        PARTS.map do |part|
          Nabu::Adapter::HttpProbeTarget.new(
            label: part.filename, zip_url: part.url, metadata_url: nil,
            state_subdir: part.dir, state_file: Nabu::FileFetch::STATE_FILE
          )
        end
      end

      # +pins+ (filename => git blob id) exists for the WebMock'd fetch
      # tests — real syncs keep the frozen pins.
      def initialize(pins: PARTS.to_h { |p| [p.filename, p.blob] })
        super()
        @pins = pins
      end

      # One DocumentRef per book in each TAHOT file, in canonical order. A
      # workdir without the files yields nothing.
      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        refs = tahot_files(workdir).flat_map do |path|
          parser.books(path).filter_map do |book|
            tail, title = BOOKS[book]
            next unless tail # counted unrecognized by discovery_skips

            Nabu::DocumentRef.new(
              source_id: manifest.id,
              id: "urn:nabu:stepbible-tahot:#{tail}",
              path: File.expand_path(path),
              metadata: { "book" => book, "title" => title }
            )
          end
        end
        refs.sort_by { |ref| BOOK_ORDER.fetch(ref.metadata["book"]) }.each(&block)
      end

      # A book code outside the 39, or any other .txt in the tree, is
      # unrecognized (nothing in this tree is skipped by rule: #fetch only
      # writes the TAHOT files).
      def discovery_skips(workdir)
        unrecognized = 0
        notes = []
        text_files(workdir).each do |path|
          name = File.basename(path)
          if name.start_with?(ACCEPTED_PREFIX)
            unknown = parser.books(path) - BOOKS.keys
            unrecognized += unknown.size
            notes.concat(unknown.map { |book| "#{name}: unknown book code #{book.inspect}" })
          else
            unrecognized += 1
            notes << "#{name}: unrecognized .txt in the TAHOT tree"
          end
        end
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: 0, unrecognized: unrecognized, notes: notes)
      end

      def parse(document_ref)
        parser.parse(document_ref.path,
                     book: document_ref.metadata.fetch("book"),
                     urn: document_ref.id,
                     title: document_ref.metadata["title"])
      end

      # All four files prepare (download + pin check) before any is written.
      def fetch(workdir, progress: nil, force: false)
        fetches = PARTS.map do |part|
          FileFetch.new(url: part.url, dir: File.join(workdir, part.dir), filename: part.filename,
                        attic_dir: File.join(workdir, ATTIC_DIRNAME, part.dir), progress: progress)
        end
        fetches.each(&:prepare!)
        PARTS.zip(fetches).each { |part, fetch| verify_pin!(part, fetch) }
        guard_mass_deletion!(workdir, fetches.flat_map(&:doomed_paths), force: force)
        fetches.each(&:complete!)
        FetchReport.new(sha: COMMIT, fetched_at: Time.now, notes: attic_notes(fetches.flat_map(&:atticked)))
      rescue FileFetch::Error => e
        raise Nabu::FetchError, "stepbible-tahot fetch failed into #{workdir}: #{e.message}"
      end

      private

      def parser
        @parser ||= StepbibleTahotParser.new
      end

      def text_files(workdir)
        Dir.glob(File.join(workdir, "**", "*.txt")) # sorted by default (Ruby >= 3.0)
      end

      def tahot_files(workdir)
        text_files(workdir).select { |path| File.basename(path).start_with?(ACCEPTED_PREFIX) }
      end

      # A 304 leaves the tree that was verified when it was written.
      def verify_pin!(part, fetch)
        return if fetch.not_modified?

        expected = @pins.fetch(part.filename)
        actual = self.class.blob_id(fetch.body)
        return if actual == expected

        raise Nabu::FetchError,
              "stepbible-tahot: #{part.filename} drifted — fetched blob #{actual} != pinned " \
              "#{expected} (commit #{COMMIT[0, 12]}); review upstream and re-pin"
      end
    end
  end
end
