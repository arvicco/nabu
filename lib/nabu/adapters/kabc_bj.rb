# frozen_string_literal: true

require "digest"
require_relative "kabc_page_parser"
require_relative "hyangchal"
require_relative "../fetch/file_fetch"

module Nabu
  module Adapters
    # kabc-bj — the Korean Buddhist collected works (韓國佛敎全書, Han'guk
    # Pulgyo chŏnsŏ) as Dongguk University's Buddhist archive serves them
    # (kabc.dongguk.edu, list ABC_BJ: 324 works from Silla to Chosŏn).
    # First text: the Kyunyŏ-jŏn 均如傳 (1075), Hyŏngnyŏn Chŏng's life of
    # the Hwaŏm master Kyunyŏ (923–973), which preserves Kyunyŏ's eleven
    # songs on Samantabhadra's vows in hyangchal — the earliest Old Korean
    # held in the library beside the Samguk yusa's fourteen.
    #
    # == Upstream and grains (read 2026-12-30)
    #
    # robots.txt, for all agents: Disallow /search/, /viewer/ and /*.pdf$;
    # everything else is open. Per work upstream serves:
    #
    # - content/view?itemId=ABC_BJ&dataId=ABC_BJ_<work>_T_<nnn> — THE
    #   GRAIN: one page per fascicle or section, the text in the
    #   print-board view with the edition's line ids and its apparatus
    #   (KabcPageParser). The Kyunyŏ-jŏn is one page (ABC_BJ_H0060_T_001,
    #   vol. 4 pp. 511–517).
    # - content/list?itemId=ABC_BJ — the collection's list of works: the
    #   discovery index for a later widening (not read here; the works
    #   are named in TEXTS).
    # - content/pop_seoji and content/pop_heje — the bibliographic card and
    #   a modern Korean introduction: rejected (modern prose about the
    #   text, not the text).
    # - viewer/view (the scans), search/ and the PDFs — barred by robots.
    #
    # Reconciliation: the list's census counts 324 works in 1,183 pages;
    # this reader takes the one page TEXTS names. A widening adds rows to
    # TEXTS (or reads the list) and moves the fetch to the paced crawl.
    #
    # == Identity
    #
    # One document per text, urn:nabu:kabc-bj:<work> (H0060); its pages in
    # TEXTS order. A passage per division of the page, cited by the page's
    # own heading number (010T = the first song); the front is "head". A
    # text of several pages prefixes the page's number (002:001T).
    #
    # == Languages
    #
    # The document is Literary Chinese (lzh). The hyangchal posture
    # (Hyangchal) restages the passages written in hyangchal as Old Korean
    # (oko): the Kyunyŏ-jŏn's eleven songs. The Chinese renderings of the
    # songs (Ch'oe Haenggwi's eleven 頌 of 967, part eight) stay lzh.
    #
    # == License
    #
    # No licence line on the text page; the site footer (2026-12-24): "Copyright©
    # Dongguk Univ. All Rights Reserved". The text is of 1075; the edition
    # (the collected works' keyed text and apparatus) is Dongguk's. All
    # rights reserved, no licence → research_private, credited (the Corpus
    # Thomisticum precedent).
    class KabcBj < Nabu::Adapter
      SLUG = "kabc-bj"
      ITEM_ID = "ABC_BJ"
      VIEW_URL = "https://kabc.dongguk.edu/content/view?itemId=#{ITEM_ID}&dataId=%s".freeze
      PAGE_FILE = "page.html"
      LANGUAGE = "lzh"
      DATA_ID = /\AABC_BJ_(?<work>H\d{4})_T_(?<page>\d{3})\z/

      Text = Data.define(:work, :data_ids, :date, :genre, :author, :splits)

      TEXTS = [
        Text.new(
          work: "H0060", data_ids: %w[ABC_BJ_H0060_T_001],
          # The preface: begun at the request of 咸雍十年 (1074) "first month
          # of summer", finished the next spring; the after-preface is dated
          # 咸雍十一年正月 (1075). Class composition.
          date: { "not_before" => 1075, "not_after" => 1075, "class" => "composition",
                  "raw" => "咸雍十一年正月 (1075), the after-preface; the preface tells of the work begun in 1074" },
          genre: "life", author: "赫連挺 (Hyŏngnyŏn Chŏng)",
          # The eleventh song (020T) runs into its part's narration in one
          # paragraph upstream; the narration resumes part seven (009T) at
          # this line. The eleventh Chinese rendering (032T) is followed by
          # part eight's closing narration (右歌詩成 …) with no heading of its
          # own; it resumes part eight (021T).
          splits: { "004_0514_b_03L" => KabcPageParser::Split.new(citation: "009T.2", resumes: "009T"),
                    "004_0516_a_11L" => KabcPageParser::Split.new(citation: "021T.2", resumes: "021T") }
        )
      ].freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "Korean Buddhist collected works 韓國佛敎全書 (Dongguk University Buddhist archive)",
        license: "All rights reserved (class research_private). No licence line on the text pages; the " \
                 "site footer, verbatim (kabc.dongguk.edu, read 2026-12-24): \"Copyright© Dongguk Univ. All " \
                 "Rights Reserved\". The texts are pre-modern; held for private research and credited",
        license_class: "research_private",
        upstream_url: "https://kabc.dongguk.edu/content/list?itemId=#{ITEM_ID}",
        parser_family: "kabc-html",
        credit: "Han'guk Pulgyo chŏnsŏ 韓國佛敎全書, Dongguk University Press; the Dongguk University " \
                "Buddhist archive (kabc.dongguk.edu)"
      )

      def self.manifest = MANIFEST

      def self.page_url(data_id) = format(VIEW_URL, data_id)

      # The page is generated per request (no Last-Modified): the probe
      # reaches it and records the body's sha in the fetch state.
      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        TEXTS.flat_map(&:data_ids).map do |data_id|
          Nabu::Adapter::HttpProbeTarget.new(label: data_id, zip_url: page_url(data_id), metadata_url: nil,
                                             state_subdir: data_id, state_file: Nabu::FileFetch::STATE_FILE)
        end
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        TEXTS.each do |text|
          pages = text.data_ids.map { |data_id| File.join(workdir, data_id, PAGE_FILE) }
          next unless pages.all? { |page| File.file?(page) }

          yield Nabu::DocumentRef.new(source_id: SLUG, id: urn(text), path: File.expand_path(pages.first),
                                      metadata: { "work" => text.work, "data_ids" => text.data_ids })
        end
      end

      # Page directories no row of TEXTS names are unrecognized, loudly.
      def discovery_skips(workdir)
        known = TEXTS.flat_map(&:data_ids)
        strays = Dir.exist?(workdir) ? Dir.children(workdir).grep(DATA_ID) - known : []
        Nabu::Adapter::DiscoverySkips.new(unrecognized: strays.size,
                                          notes: strays.sort.map { |entry| "page not in TEXTS: #{entry}" })
      end

      def parse(document_ref)
        text = TEXTS.find { |candidate| urn(candidate) == document_ref.id } or
          raise Nabu::ParseError, "#{SLUG}: #{document_ref.id} is not in TEXTS"
        root = File.dirname(document_ref.path, 2)
        pages = text.data_ids.map do |data_id|
          KabcPageParser.new.parse(File.join(root, data_id, PAGE_FILE), splits: text.splits)
        end
        Hyangchal.restage(build_document(document_ref, text, pages))
      rescue Nabu::ValidationError, Normalize::EncodingError => e
        raise Nabu::ParseError, "#{SLUG}: #{document_ref.id}: #{e.message}"
      end

      # One FileFetch per page, each in its own directory (the fetch state
      # file is per directory). The page carries no Last-Modified, so every
      # sync reads it again; an unchanged body re-parses to the same rows.
      def fetch(workdir, progress: nil, force: false)
        shas = TEXTS.flat_map(&:data_ids).map do |data_id|
          fetch_page(workdir, data_id, progress: progress, force: force)
        end
        FetchReport.new(sha: Digest::SHA256.hexdigest(shas.join(" ")), fetched_at: Time.now, notes: [])
      rescue FileFetch::Error => e
        raise Nabu::FetchError, "#{SLUG} fetch failed into #{workdir}: #{e.message}"
      end

      private

      def urn(text) = "urn:nabu:#{SLUG}:#{text.work}"

      def fetch_page(workdir, data_id, progress:, force:)
        dir = File.join(workdir, data_id)
        progress&.call("#{SLUG}: #{data_id}")
        fetch = FileFetch.new(url: self.class.page_url(data_id), dir: dir, filename: PAGE_FILE,
                              attic_dir: File.join(workdir, ATTIC_DIRNAME, data_id), progress: progress)
        fetch.prepare!
        guard_mass_deletion!(dir, fetch.doomed_paths, force: force)
        fetch.complete!
        fetch.sha
      end

      def build_document(document_ref, text, pages)
        document = Nabu::Document.new(
          urn: document_ref.id, language: LANGUAGE, canonical_path: document_ref.path,
          title: Normalize.nfc(pages.first.title), metadata: metadata(text, pages)
        )
        sequence = 0
        pages.each_with_index do |page, index|
          prefix = text.data_ids.size > 1 ? format("%03d:", index + 1) : ""
          page.divisions.each do |division|
            next if division.text.empty?

            document << passage(document_ref.id, "#{prefix}#{division.citation}", division, sequence)
            sequence += 1
          end
        end
        document
      end

      def passage(urn, citation, division, sequence)
        Nabu::Passage.new(urn: "#{urn}:#{citation}", language: LANGUAGE, text: Normalize.nfc(division.text),
                          annotations: annotations(division), sequence: sequence)
      end

      def annotations(division)
        {
          "heading" => division.heading && Normalize.nfc(division.heading),
          "within" => division.within && Normalize.nfc(division.within),
          "first_line" => division.first_line, "last_line" => division.last_line,
          "notes" => joined(division.notes, "\n"), "apparatus" => joined(division.apparatus, "\n"),
          "leaves" => joined(division.leaves, " ")
        }.compact
      end

      def joined(items, separator) = items.empty? ? nil : Normalize.nfc(items.join(separator))

      # Volume and page span from the first and last line ids
      # (004_0511_a_01L … 004_0517_a_10L → vol. 4, pp. 511–517).
      def metadata(text, pages)
        first = pages.first.first_line.to_s.split("_")
        last = pages.last.last_line.to_s.split("_")
        {
          "data_ids" => text.data_ids, "date" => text.date, "genre" => text.genre, "author" => text.author,
          "collection" => "韓國佛敎全書 (Han'guk Pulgyo chŏnsŏ)",
          "volume" => first[0] && Integer(first[0], 10),
          "pages" => first[1] && "#{Integer(first[1], 10)}–#{Integer(last[1], 10)}"
        }.compact
      end
    end
  end
end
