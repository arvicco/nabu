# frozen_string_literal: true

module Nabu
  module Adapters
    # The census of ko-wikisource-mk: which pages of Korean Wikisource are
    # read, in which grain, and what each work is. Read first-hand
    # 2026-12-28 (the work pages, their scan Indexes' page lists, a sample
    # of scan pages per work).
    #
    # == Taken (keyed text; the full read is ~35 api.php requests)
    #
    #   work page                  grain       what upstream holds
    #   용비어천가                   cantos      one page, all 125 cantos (2026-08-18)
    #   석보상절/권20, 권21           lines       keyed in full on the work page
    #                                           (104,658 / 95,069 bytes), from the
    #                                           Sejong Korean Classics transcription;
    #                                           the volume's first leaf is lost
    #   석보상절/권23                 pages       scan pages 3–120 of 석보상절 제23.pdf:
    #                                           114 keyed + 1 proofread, 3 without text
    #   월인석보/권25                 pages       Weolinseokbo Vol. 25.djvu 2–284: 282
    #                                           keyed, 1 without text
    #   훈민정음언해                  pages       훈민정음 석보상절 월인천강지곡.pdf 3–32:
    #                                           30 keyed
    #   내훈/서, 권1, 권2, 권3         pages       내훈 01–03 (규장각, 1611).pdf: 277
    #                                           keyed scan pages, 3 without text, and
    #                                           two leaves the scans lack keyed on the
    #                                           work pages from another copy
    #   구급방언해/상, 하             paragraphs  keyed in full on the work pages
    #                                           (166,916 / 149,606 bytes)
    #   언역 분류두공부시 (001–024).pdf index      the 1632 Tusi ŏnhae, one scan Index
    #                                           per volume: vols. 1–11 keyed in full
    #                                           (613 pages), vol. 12 keyed to page 22
    #                                           of 44, vols. 13–24 scans only
    #
    # == Skipped by rule (counted in discovery_skips, each with a specimen
    #    in the fixtures)
    #
    #   a scan page without text (ProofreadPage quality 0: covers, blank
    #   leaves) — no passage; a scan page a work names but upstream never
    #   created; a Tusi volume with no keyed page (scans only, vols. 13–24).
    #
    # == Left out (not fetched)
    #
    # the other volumes of the Sŏkpo sangjŏl (3, 6, 9, 11, 13, 19, 24) and
    # the Wŏrin sŏkpo (1–23) — not in this census; the Hunmin chŏngŭm
    # haerye (Literary Chinese, scan transclusion of the 1940 facsimile);
    # the Tusi ŏnhae first edition (초간본), not read in this census; the
    # Samgang haengsil-to ŏnhae, not read in this census.
    #
    # == Dates (each work's own; the handbook named per work)
    #
    # Composition dates, class "composition", from Lee & Ramsey, A History
    # of the Korean Language (Cambridge UP, 2011), ch. 5 (the sources of
    # Late Middle Korean), and the Encyclopedia of Korean Culture
    # (한국민족문화대백과사전) entry for each work: the Sŏkpo sangjŏl 1447
    # (compiled 1447, printed 1449); the Wŏrin sŏkpo 1459; the Hunmin
    # chŏngŭm ŏnhae about 1459 (its oldest witness heads the 1459 Wŏrin
    # sŏkpo; translated after the 1446 promulgation — envelope 1446–1459);
    # the Naehun 1475 (Queen Sohye); the Kugŭppang ŏnhae 1466. The Tusi
    # ŏnhae of 1632 is a recut of the 1481 first edition with its language
    # revised: dated 1632 from its Index's own year field (no class, the
    # Yongbi precedent) — Early Modern Korean, never Middle Korean by
    # default. The witnesses keyed ride "witness": the Naehun from the 1611
    # Kyujanggak woodblock (no tone dots), the Kugŭppang from a mid-16th-c.
    # recut.
    module KoWikisourceMkWorks
      Work = Data.define(:slug, :title, :grain, :layout, :language, :date, :witness) do
        def initialize(slug:, title:, grain:, layout: :prose, language: "okm", date: nil, witness: nil)
          super
        end
      end

      def self.composition(first, last, raw)
        { "not_before" => first, "not_after" => last, "raw" => raw, "class" => "composition" }
      end

      SEOKBO = composition(1447, 1447, "1447 (compiled; printed 1449)")
      WORIN = composition(1459, 1459, "1459")
      HUNMIN = composition(1446, 1459, "c. 1459 (oldest witness: the Wŏrin sŏkpo of 1459)")
      NAEHUN = composition(1475, 1475, "1475")
      GUGEUP = composition(1466, 1466, "1466")
      NAEHUN_WITNESS = "the 1611 Kyujanggak woodblock (no tone dots)"

      # The scan Index of each Tusi ŏnhae volume, the title prefix the
      # listing reads, and the volumes upstream holds an Index for.
      TUSI_INDEX = "언역 분류두공부시 (%03d).pdf"
      TUSI_PREFIX = "언역 분류두공부시 ("
      # const: the 24 volume Indexes of the 1632 Tusi ŏnhae on the wiki (census 2026-12-28)
      TUSI_VOLUMES = (1..24)
      TUSI_DATE = { "not_before" => 1632, "not_after" => 1632,
                    "raw" => "1632 (the revised recut; first edition 1481)" }.freeze

      WORKS = [
        Work.new(slug: "yongbieocheonga", title: "용비어천가", grain: :cantos),
        Work.new(slug: "seokbo-sangjeol-20", title: "석보상절/권20", grain: :lines, date: SEOKBO),
        Work.new(slug: "seokbo-sangjeol-21", title: "석보상절/권21", grain: :lines, date: SEOKBO),
        Work.new(slug: "seokbo-sangjeol-23", title: "석보상절/권23", grain: :pages, layout: :large_type,
                 date: SEOKBO),
        Work.new(slug: "worin-seokbo-25", title: "월인석보/권25", grain: :pages, layout: :large_type, date: WORIN),
        Work.new(slug: "hunmin-jeongeum-eonhae", title: "훈민정음언해", grain: :pages, layout: :large_type,
                 date: HUNMIN),
        Work.new(slug: "naehun-seo", title: "내훈/서", grain: :pages, layout: :gugyeol_lines, date: NAEHUN,
                 witness: NAEHUN_WITNESS),
        Work.new(slug: "naehun-1", title: "내훈/권1", grain: :pages, layout: :gugyeol_lines, date: NAEHUN,
                 witness: NAEHUN_WITNESS),
        Work.new(slug: "naehun-2", title: "내훈/권2", grain: :pages, layout: :gugyeol_lines, date: NAEHUN,
                 witness: NAEHUN_WITNESS),
        Work.new(slug: "naehun-3", title: "내훈/권3", grain: :pages, layout: :gugyeol_lines, date: NAEHUN,
                 witness: NAEHUN_WITNESS),
        Work.new(slug: "gugeupbang-eonhae-sang", title: "구급방언해/상", grain: :paragraphs,
                 layout: :hangul_blocks, date: GUGEUP, witness: "a mid-16th-century recut"),
        Work.new(slug: "gugeupbang-eonhae-ha", title: "구급방언해/하", grain: :paragraphs,
                 layout: :hangul_blocks, date: GUGEUP, witness: "a mid-16th-century recut")
      ].freeze

      TUSI = TUSI_VOLUMES.map do |volume|
        Work.new(slug: format("tusi-eonhae-1632-%02d", volume), title: "색인:#{format(TUSI_INDEX, volume)}",
                 grain: :index, layout: :tusi, language: "ko", date: TUSI_DATE,
                 witness: "the 1632 recut, keyed from a 24-volume manuscript copy collated with the woodblock")
      end.freeze

      BY_SLUG = (WORKS + TUSI).to_h { |work| [work.slug, work] }.freeze

      # The page-title namespace of the scan pages (ProofreadPage's Page:).
      PAGE_NS = 250
      PAGE_PREFIX = "페이지:"

      # const: the full read, about — the census of 2026-12-28: one batch of
      # work pages, the Tusi listing (2 × 500), the scan pages in batches of
      # 50 (≈ 711 named by the works' <pages> tags + 635 Tusi pages)
      FETCH_REQUESTS = 35
    end
  end
end
