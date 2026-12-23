# frozen_string_literal: true

require_relative "../manual_drop"
require_relative "seekable_zip"
require_relative "source_read"

module Nabu
  module Adapters
    # lnb-newspapers — five German-language newspapers of Riga and Libau
    # (Liepāja), 1802–1939, as the National Library of Latvia (Latvijas
    # Nacionālā bibliotēka, LNB) digitized them: Rigasche Zeitung
    # (1802–1919), Düna-Zeitung (1887–1909), Libausche Zeitung
    # (1858–1939), Rigasche Rundschau (1895–1939) and its illustrated
    # supplement, Illustrierte Beilage der Rigaschen Rundschau
    # (1901–1914) — the daily press of the Baltic Germans. The text is the
    # library's UNCORRECTED machine reading (OCR) of the page scans, much
    # of it Fraktur type: it reads with OCR errors, badly on worn pages.
    #
    # == Acquisition (ManualDrop — docs/manual/lnb-newspapers.md)
    #
    # The library's corpora on dati.lnb.lv are not downloadable; the plain-
    # text archives are sent free of charge on request (dh@lnb.lv), one zip
    # per title. `nabu sync lnb-newspapers` takes the five zips from
    # incoming/lnb-newspapers/, validates each (an archive whose first
    # member is a segment file of its own title), moves them into
    # canonical/lnb-newspapers/ with the sha-stamped `.manual-fetch.json`,
    # and every parse reads the zips IN PLACE (SeekableZip: the central
    # directory streamed in bounded chunks, one member inflated at a time —
    # the archives hold up to 517,781 members and 1.85 GB unpacked; nothing
    # is unpacked, no title is ever held in memory).
    #
    # == Grains (census of the five archives as received, 2026-12-23)
    #
    # Every member is one SEGMENT of one issue page, named
    #   <year>/<code><year>[s<series>]n<issue>_<page>_plaintext_s<segment>.txt
    # (e.g. 1887/duze1887s01n000_001_plaintext_s01.txt): the title code
    # (TITLES), the year (the folder repeats it — 0 disagreements), an
    # optional series part (s01: all of duze; rzei but 94 files of 1885;
    # lzpo but its 3,644 files of 1885; riru only from 1921 on; never
    # rirt), the issue
    # number (1–3 digits — riru writes n18 and n187 side by side, lzpo
    # 1918 and rzei 1919 write n01 — with a letter suffix for a second
    # issue under one number, n291a, or a range for a double issue,
    # rirt n007-008; n000 marks an issue the library could not number:
    # one duze 1887 issue whose header prints 416, five rirt issues
    # whose header prints 0), the page (3 digits) and the segment's
    # ordinal in the issue (s01… — contiguous from 1 in every issue,
    # running across pages in page order). No two spellings of one
    # number collide inside a year, so the file-name stem IS the issue id.
    # The members carry no directory entries and no other file.
    #
    # - DOCUMENT = the ISSUE: the members sharing a stem, urn
    #   urn:nabu:lnb-newspapers:<stem> ("rzei1802s01n001"). Every issue's
    #   members are one contiguous run of the central directory (census:
    #   0 breaks; discovery checks it and refuses an archive that splits
    #   an issue).
    # - PASSAGE = the SEGMENT, in segment order, urn …:<stem>:s<n> (the
    #   file's own segment token, "s01"). A segment is one ARTICLE as the
    #   library's layout analysis cut it (read across titles and decades,
    #   2026-12-23: an article or a column-section block — "Inland.",
    #   "Ausland.", "Vermischtes.", a dispatch "Paris, den 18ten
    #   December.", a serial instalment with its byline, an advertisement
    #   block, the masthead), each file a 12-line header (title, subTitle,
    #   creator, section, articlePage, issue, publicationYear,
    #   publicationPlace, sourceTitle, fileName, uriDOM, publicationLink —
    #   the supplement's lack the last), a blank line, then the text,
    #   which repeats the article's heading as printed. A segment with no
    #   text after its header (218 in all: duze 10, riru 208) mints no
    #   passage; its token rides "empty_segments". An issue none of whose
    #   segments carries text is skipped (counted; the census found none).
    #
    # Rejected grains — none inside the archives. Not delivered: the METS/
    # ALTO page files and the PDFs (by the library's letter: only in joint
    # projects or for a fee); the dati.lnb.lv corpus interface (not a
    # download).
    #
    # Reconciliation (the archives' own counts; the library's letter
    # names no issue count): 1,197,119 members = 1,197,119 segment files
    # in 56,999 issues — rzei 345,217 / 21,487, duze 117,024 / 6,507,
    # lzpo 215,871 / 17,382, riru 517,781 / 11,462, rirt 1,226 / 161 —
    # 0 unrecognized. A dry parse of all five archives through this
    # adapter (2026-12-23): 56,999 documents / 1,196,901 passages (the
    # 1,197,119 segments less the 218 header-only), 0 errors, 0 skipped,
    # 5.0 GB of passage text. Year gaps are the holdings' own (rzei 1882, 1889–
    # 1906, 1916; lzpo 1863, 1890, 1895–97, 1903, 1907–13; riru 1916–18,
    # and 1908 holds 2 issues).
    #
    # == Mined axes
    #
    # - date: the YEAR only — the file name and the header carry the year
    #   and the running number, never the day (declared coarseness: the
    #   masthead's printed date is OCR text, not a field). A one-year
    #   envelope, no class (the issue IS the text's publication, the
    #   delpher-newspapers stance); "raw" names the year and the number.
    # - place: the header's publicationPlace verbatim (Riga, Libau).
    # - kind: the whole source is the periodical press (kind_map
    #   source_kind periodical/newspaper).
    # - paper: the header's sourceTitle (facet series); the title's
    #   dataset record rides "dataset" — the citation the library asks for.
    # - per passage: the header's title, subTitle, creator (the byline),
    #   section and articlePage, verbatim when not empty.
    # - text_nature "machine-ocr", with the OCR note.
    # - language: German (de) on every issue, and no per-segment language.
    #   Measured over all 1,197,119 segments (2026-12-23): segments whose
    #   letters are mostly Cyrillic number rzei 157, lzpo 64, duze 6,
    #   riru 0, rirt 0 — some real Russian (official notices, "Публикацiя"
    #   in 1826), but the four rzei issues that are Cyrillic throughout
    #   (1885 n001, n005, n006, n007) are GERMAN Fraktur the OCR read with
    #   Cyrillic glyphs ("Ьег" for "der", even a Russian-word test passes
    #   them), so a script test cannot tell the two apart; Latvian
    #   function words lead in a few hundred segments (lzpo 452 — the
    #   1915 Libau sheets' Latvian page, advertisements). All stay inside
    #   their German issues under the issue's code.
    #
    # == Licence
    #
    # Public-domain newspapers (1802–1939), sent by the National Library of
    # Latvia by email of 2026-12-21 on these terms: acknowledge the
    # National Library of Latvia, cite the five dataset records, tell the
    # library of publications → attribution.
    class LnbNewspapers < Nabu::Adapter
      SLUG = "lnb-newspapers"
      URN_PREFIX = "urn:nabu:lnb-newspapers:"
      LANGUAGE = "de"

      # One received archive: its title code, file name, the paper's name,
      # its place of publication and the library's dataset record.
      Title = Data.define(:code, :archive, :name, :place, :dataset)

      TITLES = [
        Title.new("rzei", "rzei_1802_1919.zip", "Rigasche Zeitung", "Riga",
                  "https://dom.lndb.lv/data/obj/1062448"),
        Title.new("duze", "duze_1887_1909.zip", "Düna-Zeitung", "Riga",
                  "https://dom.lndb.lv/data/obj/1722906"),
        Title.new("lzpo", "lzpo_1858_1939.zip", "Libausche Zeitung", "Libau",
                  "https://dom.lndb.lv/data/obj/1722933"),
        Title.new("riru", "riru_1895_1939.zip", "Rigasche Rundschau", "Riga",
                  "https://dom.lndb.lv/data/obj/1723129.html"),
        Title.new("rirt", "rirt_1901_1914.zip", "Illustrierte Beilage der Rigaschen Rundschau", "Riga",
                  "https://dom.lndb.lv/data/obj/1723137")
      ].freeze

      MEMBER = %r{\A(?<year>\d{4})/(?<stem>(?<code>[a-z]{4})\k<year>(?:s(?<series>\d\d))?
                  n(?<issue>\d+(?:-\d+)?[a-z]?))_(?<page>\d{3})_plaintext_s(?<segment>\d+)\.txt\z}x

      # A ref's members ride as ONE flat Integer array (MEMBER_FIELDS per
      # member: local-header offset, compressed size, uncompressed size,
      # crc-32, method, page, segment) — 57k refs, 1.2M members: compact
      # in memory, JSON data as a ref must be, cheap to hand to a parse
      # worker; the member name is rebuilt from the stem (the census
      # rebuilt all 1,197,119 names exactly).
      MEMBER_FIELDS = 7

      OCR_NOTE = "The National Library of Latvia's uncorrected machine reading (OCR) of the page " \
                 "scans, mostly Fraktur type: OCR errors throughout, unreadable on worn pages."

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "Baltic German newspapers of Riga and Libau, 1802–1939 (National Library of Latvia)",
        license: "Public-domain newspapers (1802–1939). The plain-text archives were sent by the " \
                 "National Library of Latvia (email, 2026-12-21) on these terms: acknowledge the " \
                 "National Library of Latvia, cite the dataset records, and tell the library of " \
                 "publications.",
        license_class: "attribution",
        upstream_url: "https://dati.lnb.lv/",
        parser_family: "lnb-plaintext",
        credit: "National Library of Latvia (Latvijas Nacionālā bibliotēka) — datasets: " \
                "Rigasche Zeitung https://dom.lndb.lv/data/obj/1062448; " \
                "Düna-Zeitung https://dom.lndb.lv/data/obj/1722906; " \
                "Libausche Zeitung https://dom.lndb.lv/data/obj/1722933; " \
                "Rigasche Rundschau https://dom.lndb.lv/data/obj/1723129.html; " \
                "Illustrierte Beilage der Rigaschen Rundschau https://dom.lndb.lv/data/obj/1723137"
      )

      def self.manifest = MANIFEST

      # Parallel replay (audited): #parse opens its own handle on the
      # archive and reads only its ref's members — a pure function of the
      # ref and the archive bytes; nothing opened at discovery crosses.
      def self.parallel_parse? = true

      # A ManualDrop source has no fetch URL to drift against; the probe
      # HEADs the library's open-data portal for liveness only.
      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(
          label: "dati.lnb.lv", zip_url: MANIFEST.upstream_url, metadata_url: nil,
          state_subdir: "", liveness_only: true
        )]
      end

      def self.title(code) = TITLES.find { |t| t.code == code }

      def self.drop_dir(workdir)
        File.expand_path(File.join("..", "..", "incoming", SLUG), workdir)
      end

      def self.manual_acquisition
        @manual_acquisition ||= ManualDrop::Spec.new(
          slug: SLUG,
          upstream_url: "the National Library of Latvia, on request (dh@lnb.lv); the titles' " \
                        "dataset records are #{TITLES.map(&:dataset).join(', ')}",
          steps: [
            "Ask the National Library of Latvia (dh@lnb.lv) for the plain-text archives of the five " \
            "titles: Rigasche Zeitung, Düna-Zeitung, Libausche Zeitung, Rigasche Rundschau and its " \
            "illustrated supplement (sent free of charge within about two weeks, as a download link)",
            "Download the five zips and drop them as received — do not unpack or rename them"
          ],
          files: TITLES.map do |t|
            ManualDrop::FileSpec.new(
              name: t.archive, description: "#{t.name}: plain-text segments <year>/#{t.code}<year>…txt",
              required: true, sniff: ->(path) { archive_complaint(path, t.code) }
            )
          end,
          refresh_hint: "A re-sent archive drops the same way; the sha pin makes an identical " \
                        "re-drop a no-op."
        )
      end

      # nil when the archive's first member is a segment of +code+.
      def self.archive_complaint(path, code)
        SeekableZip.open(path) do |zip|
          first = zip.each_entry.first or return "an empty archive"
          match = MEMBER.match(member_name(first))
          return nil if match && match[:code] == code

          "its first member #{member_name(first).inspect} is not a #{code} segment file"
        end
      rescue SeekableZip::Error => e
        "not a readable zip (#{e.message})"
      end

      def self.member_name(entry) = entry.name.b.dup.force_encoding(Encoding::UTF_8).scrub

      def fetch(workdir, progress: nil, force: false) # rubocop:disable Lint/UnusedMethodArgument
        result = Nabu::ManualDrop.sync!(
          spec: self.class.manual_acquisition, drop_dir: self.class.drop_dir(workdir),
          dir: workdir, attic_dir: File.join(workdir, ATTIC_DIRNAME), progress: progress
        )
        FetchReport.new(sha: result.sha, fetched_at: Time.now,
                        notes: result.not_modified ? "already up to date (held manual ingest)" : nil)
      end

      # One ref per issue, archives in TITLES order, issues in archive order.
      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        held_titles(workdir).each do |title, path|
          each_issue(path, title) { |issue| block.call(ref_for(title, path, issue)) }
        end
      end

      def discovery_skips(workdir)
        notes = []
        unrecognized = 0
        held_titles(workdir).each do |title, path|
          SeekableZip.open(path) do |zip|
            zip.each_entry do |entry|
              next if segment?(entry, title)

              unrecognized += 1
              notes << "#{title.archive}: unrecognized member #{self.class.member_name(entry)}" if notes.size < 20
            end
          end
        end
        Nabu::Adapter::DiscoverySkips.new(unrecognized: unrecognized, notes: notes)
      end

      def parse(document_ref)
        meta = document_ref.metadata
        title = self.class.title(meta.fetch("title_code"))
        segments = read_segments(document_ref.path, meta.fetch("year"), meta.fetch("stem"), meta.fetch("members"))
        IssueBuilder.new(ref: document_ref, title: title, segments: segments).call
      rescue SeekableZip::Error => e
        raise Nabu::ParseError, "#{document_ref.id}: #{e.message}"
      end

      private

      # [[Title, archive path], …] for the archives present, TITLES order.
      def held_titles(workdir)
        TITLES.filter_map do |title|
          path = File.join(workdir, title.archive)
          [title, File.expand_path(path)] if File.file?(path)
        end
      end

      def segment?(entry, title)
        match = MEMBER.match(self.class.member_name(entry))
        match && match[:code] == title.code
      end

      # Yields {year:, stem:, issue:, series:, members: flat Integer Array}
      # per contiguous run of one stem; a stem that recurs after another
      # refuses the archive (the census found none).
      def each_issue(path, title)
        seen = {}
        current = nil
        SeekableZip.open(path) do |zip|
          zip.each_entry do |entry|
            match = MEMBER.match(self.class.member_name(entry))
            next unless match && match[:code] == title.code

            if current.nil? || current[:stem] != match[:stem]
              yield current if current
              if seen[match[:stem]]
                raise Nabu::FetchError, "#{title.archive}: issue #{match[:stem]} is split across the archive " \
                                        "(its members are not one contiguous run)"
              end
              seen[match[:stem]] = true
              current = { year: match[:year], stem: match[:stem], issue: match[:issue], series: match[:series],
                          members: [] }
            end
            current[:members].push(entry.local_header_offset, entry.compressed_size, entry.uncompressed_size,
                                   entry.crc32, entry.compression, Integer(match[:page], 10),
                                   Integer(match[:segment], 10))
          end
        end
        yield current if current
      end

      def ref_for(title, path, issue)
        Nabu::DocumentRef.new(
          source_id: SLUG, id: "#{URN_PREFIX}#{issue[:stem]}", path: path,
          metadata: { "title_code" => title.code, "year" => issue[:year], "stem" => issue[:stem],
                      "issue" => issue[:issue], "series" => issue[:series], "members" => issue[:members] }
        )
      end

      # [[segment token, page, text], …] in member order.
      def read_segments(path, year, stem, members)
        SourceRead.binary_file(path) do |io|
          members.each_slice(MEMBER_FIELDS).map do |offset, csize, usize, crc, method, page, segment|
            name = format("%<year>s/%<stem>s_%<page>03d_plaintext_s%<segment>02d.txt",
                          year: year, stem: stem, page: page, segment: segment)
            entry = SeekableZip::Entry.new(name: name.b, compression: method, crc32: crc, compressed_size: csize,
                                           uncompressed_size: usize, local_header_offset: offset)
            text = SourceRead.utf8(SeekableZip.extract(io, entry), label: "#{File.basename(path)}: #{name}")
            [format("s%02d", segment), page, text]
          end
        end
      end

      # One issue → a Document: segments as passages, the headers as
      # metadata and annotations (the class note's axes).
      class IssueBuilder
        HEADER_LINE = /\A(?<key>[A-Za-z]+):[ \t]?(?<value>.*)\z/
        ANNOTATION_KEYS = %w[title subTitle creator section articlePage].freeze

        def initialize(ref:, title:, segments:)
          @ref = ref
          @meta = ref.metadata
          @title = title
          @segments = segments.map { |token, page, text| [token, page, *split(text)] }
        end

        def call
          passages = []
          empty = []
          @segments.each do |token, page, header, body|
            next empty << token if body.empty?

            text = SourceRead.nfc(body, language: LANGUAGE, source: SLUG)
            passages << Nabu::Passage.new(urn: "#{@ref.id}:#{token}", language: LANGUAGE, text: text,
                                          sequence: passages.size + 1, annotations: annotations(header, page))
          end
          raise Nabu::DocumentSkipped, "#{@ref.id}: no segment carries text (#{empty.size} header-only)" if
            passages.empty?

          document = Nabu::Document.new(urn: @ref.id, language: LANGUAGE, title: document_title,
                                        canonical_path: @ref.path, metadata: metadata(empty))
          passages.each { |passage| document << passage }
          document
        end

        private

        # [header Hash, body text]: the header runs to the first blank line.
        def split(text)
          head, body = text.split(/\r?\n[ \t]*\r?\n/, 2)
          header = head.to_s.lines.each_with_object({}) do |line, fields|
            match = HEADER_LINE.match(line.chomp)
            fields[match[:key]] = match[:value].strip if match
          end
          [header, body.to_s.strip]
        end

        def annotations(header, page)
          fields = ANNOTATION_KEYS.to_h { |key| [key, header[key]] }
          fields["articlePage"] ||= page.to_s
          fields.reject { |_, value| value.nil? || value.empty? }
        end

        def first(key)
          @segments.map { |_, _, header, _| header[key] }.find { |value| value && !value.empty? }
        end

        # "Nr. 7-8" / "Nr. 291a"; n000 (the library could not number the
        # issue — its header's own number rides issue_header) reads
        # "unnumbered issue".
        def label
          number = @meta["issue"].gsub(/(?<!\d)0+(?=\d)/, "")
          number == "0" ? "unnumbered issue" : "Nr. #{number}"
        end

        def document_title = "#{paper}, #{@meta['year']}, #{label}"

        def paper = first("sourceTitle") || @title.name

        def metadata(empty)
          dom = @segments.filter_map { |_, _, header, _| header["uriDOM"] }.reject(&:empty?).uniq
          {
            "paper" => paper, "title_code" => @title.code, "issue_id" => @meta["stem"],
            "issue_number" => @meta["issue"], "issue_header" => first("issue"),
            "series" => @meta["series"] && "s#{@meta['series']}",
            "date" => { "not_before" => year, "not_after" => year,
                        "raw" => "#{@meta['year']}, #{label} (the archive names the year, never the day)" },
            "place" => first("publicationPlace") || @title.place,
            "dom_uri" => dom.first, "dom_uris" => (dom if dom.size > 1),
            "publication_link" => first("publicationLink"), "dataset" => @title.dataset,
            "archive" => @title.archive, "page_count" => @segments.map { |_, page, _, _| page }.uniq.size,
            "segment_count" => @segments.size, "empty_segments" => empty,
            "text_nature" => "machine-ocr", "ocr_note" => OCR_NOTE
          }.reject { |_, value| value.nil? || value == [] || value == "" }
        end

        def year = Integer(@meta["year"], 10)
      end
    end
  end
end
