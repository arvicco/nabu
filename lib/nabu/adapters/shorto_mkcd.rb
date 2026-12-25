# frozen_string_literal: true

require_relative "../normalize"
require_relative "../fetch/file_fetch"
require_relative "../stext_layout"
require_relative "shorto_mkcd_parser"
require_relative "shorto_mkcd_minter"

module Nabu
  module Adapters
    # H. L. Shorto, A Mon-Khmer Comparative Dictionary (Pacific Linguistics
    # 579, 2006; ed. Paul Sidwell with Doug Cooper and Christian Bauer; ANU
    # Open Research, doi:10.15144/PL-579) — the comparative lexicon of the
    # Mon-Khmer (Austroasiatic) languages Shorto worked on until his death
    # in 1995: each numbered etymon a set of Proto-Mon-Khmer
    # reconstructions with its English gloss, the supporting etymologies
    # citing reflexes in Old, Middle and Modern Mon, Old, Middle and Modern
    # Khmer, Vietnamese and Mương, the Bahnaric, Katuic, Khmuic,
    # Palaungic, Aslian and Nicobarese languages and Khasi, with Munda and
    # Austronesian comparisons. One dictionary shelf, shorto-mkcd, language
    # mkh-pro (the lect registry's codemap sends it to aav:pro, the
    # Proto-Austroasiatic stage, whose note names this book). Page reading,
    # segmentation and minting: ShortoMkcdParser.
    #
    # == Upstream and grains
    #
    # The repository record (hdl 1885/146282) serves three bundles:
    # ORIGINAL, 579_Shorto.pdf — TAKEN; TEXT, 579_Shorto.pdf.txt, DSpace's
    # flat extraction of the same text layer without the bold and italic
    # that carry the structure — REJECTED; THUMBNAIL — REJECTED. The PDF
    # (1,288 pages) holds the book TWICE: PDF pp. 1–645 (the Pacific
    # Linguistics out-of-print cover, then the book), pp. 646–1,288 the same
    # book again from its cover — the second copy is REJECTED, skipped by
    # rule. Inside the first copy:
    #   PDF pp. 1–114    cover, front matter (preface, notes, references,
    #                    abbreviations), Part 1 Vocalism, Part 2
    #                    Consonantism (prose with numbered examples) — REJECTED
    #   PDF pp. 115–577  Part 3, the Comparative Dictionary (book pp. 69–531)
    #                    — TAKEN, numbered etyma 1–2090
    #   PDF pp. 578–604  Appendix A, South Bahnaric comparisons (A1–A208)
    #                    — TAKEN
    #   PDF pp. 605–617  Appendix B, Palaungic comparisons (B1–B122) — TAKEN
    #                    ("Note that reconstructions are Proto-Mon-Khmer",
    #                    the editors' footnote to both appendices)
    #   PDF pp. 618–645  Appendix C, the semantic index to Part 3 and A, B;
    #                    Appendices D and E, two essays of Shorto's —
    #                    REJECTED
    # The book page is the PDF page less 46.
    #
    # == Reconciliation
    #
    # The editors' count (Preface): "MKCD presents 2,246 etymologies with
    # almost 30,000 lexical citations", i.e. the numbers 1–2090 and "some
    # 156 extended etyma numbers (e.g. #6a, #798a)". The full parse of the
    # pinned PDF (2026-12-25) heads 2,260 etyma in Part 3 — the 2,090
    # numbers, 538 split by Shorto into 538(I) and 538(II), and 169 lettered
    # numbers (the editors' "some 156" is approximate) — beside 245
    # Appendix A and 122 Appendix B etyma (A36b is printed twice; the second
    # takes the id A36b:2): 2,627 etymon entries. The 301 pointer blocks
    # between entries ("(*tiəʔ see 182 *tiəs blind.)") mint 374
    # cross-reference entries, one per variant form; 8 pointer blocks name
    # no number ("see following", "see preceding") and mint nothing (census
    # note). 18,795 reflex rows; Shorto's "almost 30,000 citations" count
    # the Munda, Austronesian and other comparisons and the remarks too,
    # which ride the body only.
    #
    # == Entry shape (language mkh-pro)
    #
    # - entry_id: the etymon number as printed ("1", "6a", "538(II)",
    #   "A1", "B122"); a cross-reference entry "see:<form>".
    # - headword: the first reconstruction, asterisk dropped ("ʔiʔ");
    #   headword_folded: the search form, brackets and parentheses of
    #   uncertain and optional segments dropped ("*ʔ[o]ʔ" → "ʔoʔ").
    # - gloss: the italic English gloss of the head.
    # - body: the head as printed, then each paragraph (the supporting
    #   etymologies A:, B: …, the remarks, the sources, the Munda and
    #   Austronesian comparisons) on its own line, then the book page.
    # - reflexes: one row per (language, form) of the supporting
    #   etymologies (ShortoMkcdParser::Reflexes): the registry's Old Mon
    #   (omx), Old Khmer (okz), Middle Khmer (xhm), Khmer (khm) and
    #   Vietnamese (vie) and ISO 639-3 codes for the well-identified modern
    #   languages; every other name display-only (shorto-mkcd-<name>).
    #   Shorto's arrows mark loans (borrowed: true), a "?" a doubtful
    #   comparison (uncertain: true).
    # - crossrefs: the etymon numbers cited in the entry ("Cf. 150 *y[ee]ʔ"),
    #   resolved by id; the pointer entries' "see"/"see also" targets.
    # - annotations: number, reconstructions (when more than one),
    #   etymologies (the labels), branches (Shorto's branch lists), munda
    #   (the dagger: a Munda cognate cited), austronesian (the double
    #   dagger), appendix, page.
    #
    # == License
    #
    # The repository record read 2026-12-25: dc.rights "Author/s retain
    # copyright", "CC BY-SA 4.0"; dc.rights.license "Released under Creative
    # Commons License (Attribution 4.0 International)"; dc.rights.uri
    # https://creativecommons.org/licenses/by/4.0/ — taken as CC BY-SA 4.0,
    # the narrower → attribution with the share-alike rider (the Jenner
    # precedent, the same repository and series). The PDF's first page is
    # the series' older out-of-print cover ("This PDF document may be
    # copied, printed and stored for use in libraries and for personal use.
    # It may not be reproduced for sale or distribution."), the imprint
    # "Copyright in this edition is vested with Pacific Linguistics"; the
    # record's Creative Commons release is the later statement.
    #
    # == Fetch
    #
    # One FileFetch into pl579/, sha256-pinned and verified before the tree
    # mutates (one 15 MB request). A published book: sync_policy manual; a
    # new file is an owner re-pin.
    class ShortoMkcd < Nabu::Adapter
      Part = Data.define(:key, :pages, :appendix)

      URL = "https://openresearch-repository.anu.edu.au/server/api/core/bitstreams/" \
            "e26ff727-6a02-4f3b-8436-66b3d992cda6/content"
      DIR = "pl579"
      FILE = "579_Shorto.pdf"
      SHA256 = "ec0ff984e280e96f03cc2f1085d0afac0a9b3be346d451d00a14b7f5d5056eeb"
      SLUG = "shorto-mkcd"
      TITLE = "A Mon-Khmer Comparative Dictionary (Shorto)"
      LANGUAGE = ShortoMkcdParser::Minter::LANGUAGE
      # The book page is the PDF page less this.
      FOLIO_OFFSET = 46
      PARTS = [
        Part.new(key: "3", pages: 115..577, appendix: nil),
        Part.new(key: "A", pages: 578..604, appendix: "South Bahnaric comparisons"),
        Part.new(key: "B", pages: 605..617, appendix: "Palaungic comparisons")
      ].freeze
      # The skipped-by-rule page grains of the PDF (1,288 pages).
      REJECTED_PAGES = [
        [1..114, "cover, front matter, Part 1 Vocalism and Part 2 Consonantism"],
        [618..645, "Appendix C (the semantic index) and the essays of Appendices D and E"],
        [646..1288, "the second copy of the whole book the PDF carries"]
      ].freeze
      CHUNK_PAGES = 40

      MANIFEST = Nabu::SourceManifest.new(
        id: "shorto-mkcd",
        name: "Shorto, A Mon-Khmer Comparative Dictionary (Pacific Linguistics 579)",
        license: "CC BY-SA 4.0 — the ANU Open Research record states dc.rights \"Author/s retain " \
                 "copyright\", \"CC BY-SA 4.0\" and dc.rights.license \"Released under Creative Commons " \
                 "License (Attribution 4.0 International)\"; taken as the narrower, BY-SA. Credit: H. L. " \
                 "Shorto, A Mon-Khmer Comparative Dictionary, ed. Paul Sidwell, Doug Cooper and Christian " \
                 "Bauer (Pacific Linguistics 579, ANU, 2006; doi:10.15144/PL-579).",
        license_class: "attribution",
        upstream_url: "https://doi.org/10.15144/PL-579",
        parser_family: "shorto-stext",
        credit: "H. L. Shorto, A Mon-Khmer Comparative Dictionary, ed. Paul Sidwell, Doug Cooper and " \
                "Christian Bauer (Pacific Linguistics 579; Canberra 2006), CC BY-SA 4.0"
      )

      def self.manifest = MANIFEST

      def self.content_kind = :dictionary

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(label: FILE, zip_url: URL, metadata_url: nil,
                                            state_subdir: DIR, state_file: Nabu::FileFetch::STATE_FILE)]
      end

      # +extract+ (path, "a-b") → stext XML is the mutool seam (the suite
      # runs against recorded extractions); +parts+ exists for the tests.
      def initialize(extract: nil, parts: PARTS, chunk_pages: CHUNK_PAGES, folio_offset: FOLIO_OFFSET,
                     pin: SHA256)
        super()
        @extract = extract || ->(path, pages) { Nabu::StextLayout.extract(path, pages: pages) }
        @parts = parts
        @chunk_pages = chunk_pages
        @folio_offset = folio_offset
        @pin = pin
        @census = nil
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        path = File.join(workdir, DIR, FILE)
        return unless File.file?(path)

        yield Nabu::DocumentRef.new(source_id: manifest.id, id: "#{manifest.id}:579", path: File.expand_path(path),
                                    metadata: { "volume" => "579" })
      end

      # The rejected page grains and the census of the last parse.
      def discovery_skips(_workdir)
        census = @census
        return DiscoverySkips.new(skipped_by_rule: 0, notes: ["entry census rides the parse — none ran"]) unless census

        notes = REJECTED_PAGES.map do |range, what|
          "#{FILE}: PDF pp. #{range.first}–#{range.last}, #{what}, skipped by rule"
        end
        notes << "#{FILE}: #{census[:etyma]} etymon entries, #{census[:pointers]} cross-reference entries " \
                 "from #{census[:pointer_blocks]} pointer blocks; #{census[:reflexes]} reflex rows"
        if census[:pointer_blocks_without_target].positive?
          notes << "#{FILE}: #{census[:pointer_blocks_without_target]} pointer blocks point without a form and " \
                   "number (\"see following\", \"see preceding\") and mint nothing"
        end
        notes << "#{FILE}: census #{census[:minter].inspect}; segmenter #{census[:segmenter].inspect}"
        skipped = REJECTED_PAGES.sum { |range, _| range.size } + census[:pointer_blocks_without_target]
        DiscoverySkips.new(skipped_by_rule: skipped, notes: notes)
      end

      def parse(document_ref)
        records = segment(document_ref.path)
        document = Nabu::DictionaryDocument.new(slug: SLUG, language: LANGUAGE, title: TITLE,
                                                canonical_path: document_ref.path)
        mint(records, document)
        document
      rescue Nabu::StextLayout::Error, Nabu::ValidationError => e
        raise Nabu::ParseError, "shorto-mkcd: #{document_ref.id}: #{e.message}"
      end

      def fetch(workdir, progress: nil, force: false)
        fetch = FileFetch.new(url: URL, dir: File.join(workdir, DIR), filename: FILE,
                              attic_dir: File.join(workdir, ATTIC_DIRNAME, DIR), progress: progress)
        fetch.prepare!
        verify_pin!(fetch) unless fetch.not_modified?
        guard_mass_deletion!(workdir, fetch.doomed_paths, force: force)
        fetch.complete!
        FetchReport.new(sha: fetch.sha, fetched_at: Time.now, notes: attic_notes(fetch.atticked))
      rescue FileFetch::Error => e
        raise Nabu::FetchError, "shorto-mkcd fetch failed into #{workdir}: #{e.message}"
      end

      private

      def verify_pin!(fetch)
        return if fetch.sha == @pin

        raise Nabu::FetchError,
              "shorto-mkcd: #{FILE} drifted — fetched sha256 #{fetch.sha} != pinned #{@pin}; " \
              "review upstream and re-pin (owner decision)"
      end

      # [[record, part], …] over every taken page, CHUNK_PAGES at a time.
      def segment(path)
        segmenter = ShortoMkcdParser::Segmenter.new
        out = []
        @parts.each do |part|
          segmenter.part!
          part.pages.each_slice(@chunk_pages) do |slice|
            xml = @extract.call(path, "#{slice.first}-#{slice.last}")
            Nabu::StextLayout.pages(xml).each_with_index do |page, i|
              segmenter.feed(ShortoMkcdParser.page_lines(page), folio: folio(page, slice.first + i, segmenter))
            end
          end
          out.concat(segmenter.finish.map { |record| [record, part] })
          segmenter.records.clear
        end
        @segmenter_anomalies = segmenter.anomalies.dup
        out
      end

      # The printed book page; the PDF page less the offset where none is
      # printed (a mismatch is counted).
      def folio(page, pdf_page, segmenter)
        printed = ShortoMkcdParser.printed_folio(page)
        counted = @folio_offset && (pdf_page - @folio_offset)
        segmenter.anomalies[:folio_mismatch] += 1 if printed && counted && printed != counted
        printed || counted
      end

      def mint(records, document)
        minters = @parts.to_h { |part| [part.key, ShortoMkcdParser::Minter.new(appendix: part.appendix)] }
        ids = Hash.new(0)
        etyma = pointers = blocks = reflexes = 0
        records.each do |record, part|
          minter = minters.fetch(part.key)
          if record.kind == :entry
            entry = minter.entry(record, ids) or next
            document << entry
            etyma += 1
            reflexes += entry.reflexes.size
          else
            blocks += 1
            minter.pointers(record, ids).each do |entry|
              document << entry
              pointers += 1
            end
          end
        end
        census = minters.values.map(&:census).reduce(Hash.new(0)) { |a, c| a.merge(c) { |_, x, y| x + y } }
        @census = { etyma: etyma, pointers: pointers, pointer_blocks: blocks, reflexes: reflexes,
                    pointer_blocks_without_target: census[:pointer_blocks_without_target],
                    minter: census.except(:pointer_blocks_without_target, :reflexes),
                    segmenter: @segmenter_anomalies }
      end
    end
  end
end
