# frozen_string_literal: true

require_relative "ia_scan_shelf"

module Nabu
  module Adapters
    # pmh — Portugaliae Monumenta Historica, the Lisbon Academy's edition of
    # the sources of medieval Portugal (Olisipone: Typis Academicis, 1856–),
    # as the archive.org scan of its LEGES ET CONSUETUDINES volume I (ed.
    # Alexandre Herculano): the Visigothic Forum Iudicum and the councils,
    # the general laws of Afonso II, Sancho II and Afonso III, then the
    # FORAIS — "Constitutiones civitatum et oppidorum vulgo foraes
    # nuncupatae", the royal and seigneurial town charters from the 11th
    # century to the end of Afonso III's reign (1279), each printed in full
    # from the chancery registers (the Livros de Doações de D. Afonso III
    # among them) and the originals — and the "Costumes e foros", the
    # municipal customaries. Page grain over the hOCR derivative pair, the
    # IaScanShelf mechanics; UNCORRECTED OCR declared.
    #
    # == Why this route (2026-12-26)
    #
    # The modern keyed edition of Afonso III's chancery register (Ventura
    # & Oliveira, Imprensa da Universidade de Coimbra, 2006–2011) is served
    # by dl.uc.pt, whose robots.txt reads "User-agent: * / Disallow: /" —
    # a rule for every agent, so no unattended fetch; its DOI resolves to
    # ucdigitalis.uc.pt, which answers a JavaScript challenge. The PMH
    # edition prints the same charters (the Viana foral of 18 June 1258
    # from the Livro I de Doações) and is in the public domain.
    #
    # == The census (archive.org, 2026-12-26)
    #
    # The title query "portugaliae monumenta historica" answers 25 items:
    # ARLIMA's Google-scan uploads of whole volumes (Leges I and II,
    # Diplomata et chartae I, Scriptores I, Inquisitiones I fasc. 1–2) and
    # single-fascicle uploads of the Leges, Scriptores and Inquisitiones.
    # ADOPTED: portugaliaemonumentahistoricalegv1, Leges et consuetudines
    # vol. I whole (982 hOCR pages, the 1856 title page; Public Domain
    # Mark) — the one whole-volume item carrying the hOCR pair. REJECTED by
    # rule (census_verdict):
    #   no_hocr — the other ARLIMA volumes (Leges II, Diplomata I,
    #     Scriptores I, Inquisitiones I): DjVu text only, no page index;
    #   folder_upload — portugaliae-monumenta-historica-leges-vol-1-fasc-2:
    #     Leges I fasc. 1, 2, 5, 6 and Leges II as five hOCR stems in one
    #     item (a volume's identity would rest on file names);
    #   not_the_work — title-query hits outside the Leges (the Scriptores,
    #     Diplomata, Inquisitiones items, and a 2019 study of the
    #     De expugnatione Olisiponis).
    # Further volumes join ITEMS when an item with the pair exists for them.
    #
    # == Language, dating, places
    #
    # lat — the laws and charters are Latin; the laws of Afonso II/III, the
    # vernacular translations of some forais and the Costumes are Old
    # Portuguese (and Leonese), and the editor's notes are Latin, his
    # prefaces Portuguese — coarse at document grain, declared. The lect
    # stage rides config/lect_overrides.yml (lat:med, approximation). The
    # date is the volume's title-page year (1856), class "edition"; each
    # charter's own year is printed in its heading, but the OCR breaks the
    # heading type (measured: 126 heading lines — a year or "absque anno"
    # — read cleanly across the forais pages, many others garbled:
    # "PENEIA / PE\ELLiI / (139" for Penela, 1137), so
    # no per-charter date or place is claimed. The imprint (Lisbon) rides
    # metadata only.
    class Pmh < IaScanShelf
      ACADEMY = "Academia Real das Sciencias de Lisboa; Alexandre Herculano (ed.)"

      ITEMS = [
        Item.new(key: "leges-1", identifier: "portugaliaemonumentahistoricalegv1",
                 file: "Portugaliae_monumenta_historica_Leg_V1", language: "lat", creator: ACADEMY,
                 title: "Portugaliae Monumenta Historica: Leges et Consuetudines, vol. I",
                 date: dated(1856), imprint: "Olisipone: Typis Academicis", genre: "laws and town charters",
                 series: "Portugaliae Monumenta Historica",
                 scan: "Google scan of a library copy, uploaded by ARLIMA (archive.org)",
                 note: "Forum Iudicum and councils; general laws to 1279; the forais (town charters) " \
                       "from the 11th century to the end of Afonso III's reign; the Costumes e foros")
      ].freeze

      SERIES_TITLE = /portugaliae monumenta historica/i
      LEGES = /leges/i

      # The machine-checkable census rule over an archive.org
      # /metadata/<identifier> response: "not_the_work" (not a Leges item
      # of the series), "no_hocr" (no hOCR derivative pair),
      # "folder_upload" (more than one hOCR stem in one item), else
      # "eligible".
      def self.census_verdict(response)
        title = response.fetch("metadata").fetch("title", "").to_s
        names = response.fetch("files", []).map { |file| file["name"] }
        stems = names.select { |name| name.end_with?(IaHocrText::SEARCHTEXT_SUFFIX) }
                     .map { |name| name.delete_suffix(IaHocrText::SEARCHTEXT_SUFFIX) }
        paired = stems.select { |stem| names.include?("#{stem}#{IaHocrText::PAGEINDEX_SUFFIX}") }
        return "not_the_work" unless title.match?(SERIES_TITLE) && title.match?(LEGES)
        return "no_hocr" if paired.empty?
        return "folder_upload" if paired.size > 1

        "eligible"
      end

      OCR_NOTE = "Uncorrected machine OCR (archive.org hOCR derivative of a Google scan), never " \
                 "proofread: the Latin of the laws and charters reads approximately; headings set in " \
                 "display type, abbreviation marks, the editor's footnote sigla and the variant " \
                 "readings at the page foot are frequently garbled, and the footnotes ride inside the " \
                 "page text. Cite the scan (ia_url)."

      MANIFEST = Nabu::SourceManifest.new(
        id: "pmh",
        name: "Portugaliae Monumenta Historica: Leges et Consuetudines I (Lisbon 1856; archive.org " \
              "scan, uncorrected OCR)",
        license: "Public domain: printed 1856 by the Academia Real das Sciencias de Lisboa, edited " \
                 "by Alexandre Herculano (died 1877); the archive.org item carries the Public Domain " \
                 "Mark 1.0. Text = archive.org's uncorrected machine OCR (hOCR derivatives)",
        license_class: "open",
        upstream_url: "https://archive.org/details/portugaliaemonumentahistoricalegv1",
        parser_family: "ia-hocr-text"
      )

      def self.manifest = MANIFEST

      private

      # The title-page year is the date — labeled "edition" (the texts are
      # 7th–13th-century; see Language, dating, places above).
      def metadata_for(item, pages, text_pages)
        super.merge("ocr_note" => OCR_NOTE, "date" => item.date.merge("class" => "edition"))
      end
    end
  end
end
