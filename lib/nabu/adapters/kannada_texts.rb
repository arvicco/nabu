# frozen_string_literal: true

require_relative "ollett_texts_base"

module Nabu
  module Adapters
    # The Kannada Digital Texts Project (P118-3; Andrew Ollett, text entry
    # Krishnaprasada G. / Adishila Publications; github.com/aso2101/
    # kannada_texts): 20 TEI files in ISO-15919 romanization — the Old
    # Kannada campū classics (Pampa's Ādipurāṇaṁ and Vikramārjunavijayaṁ of
    # 941, Ponna's Śāntipurāṇaṁ of 953, Cāvuṇḍarāya's purāṇa, Ranna's
    # Sāhasabhīmavijayaṁ and his nighaṇṭu, Nāgavarma I's Chandōmbudhi,
    # Nāgavarma II's Vardhamānapurāṇaṁ / Kāvyāvalōkanaṁ /
    # Karṇāṭakabhāṣābhūṣaṇaṁ, Nāgavarma III's Karṇāṭaka Kādambari, Janna's
    # Anantanāthapurāṇaṁ), the later śataka / ṣaṭpadi / sāṅgatya poets
    # (Harihara, Rāghavāṅka, Kanakadāsa, Ratnākaravarṇi, Saṁciya Honnamma),
    # and the 109 8th–10th-century inscriptions of G. S. Gai's Historical
    # Grammar of Old Kannada (one file, a TEI group of one text per
    # inscription). Composes the `ollett-tei` family (OllettTextsBase holds
    # identity/discovery/fetch). The README also lists a Vaḍḍārādhane that
    # is not in tei/ yet (tree census 2026-12-12) — nothing to take.
    #
    # Upstream count reconciliation (2026-12-12): 20 files under tei/,
    # 20 documents, 0 skipped by rule.
    #
    # == License (the in-file grant governs)
    #
    # README verbatim: "Unless specified otherwise, the data provided in
    # this repository is made available under a CC-BY 4.0 license." The 16
    # original TEI files DO specify otherwise — "Kannada Digital Texts
    # Project. Distributed under a Creative Commons Attribution-ShareAlike
    # 4.0 license." (census 2026-10-11) — and the in-file grant governs
    # (the Freising/DHARMA doctrine), recorded verbatim per document. The
    # four files added by 2026-12-12 specify no licence: three carry a
    # "Placeholder: … rights to be clarified before distribution."
    # availability, the Chandōmbudhi none at all. A placeholder is not a
    # licence, so the README's default governs them at face value (CC BY
    # 4.0, README_GRANT), the placeholder kept verbatim as license_in_file.
    # Both grants are class attribution.
    #
    # == Language
    #
    # kan-Latn (ISO-15919 romanized Kannada; 19 of the 20 files, two of them
    # by DEFAULT_LANGUAGE — the Ādipurāṇaṁ and the Rāmadhānyacaritre carry
    # no <text xml:lang>; tree census 2026-12-20) and san-Latn (the
    # Karṇāṭakabhāṣābhūṣaṇaṁ is a Sanskrit sūtra grammar with Kannada
    # example lists — README: "this text is in *Sanskrit* with Kannada
    # examples"; Sanskrit stanzas elsewhere). Repaired by declaration:
    # Honnamma's Hadibadeya Dharma declared <text xml:lang="san-Latn"> though
    # the sāṅgatya is Kannada → kan-Latn (keyed by its siglum HaDha; the
    # fixture pins the 2026-10-11 copy). Upstream has since corrected the
    # attribute to kan-Latn (live tree, 2026-12-20), so the repair now
    # changes nothing on the live copy — but refine_metadata still stamps
    # language_repair ("upstream <text xml:lang> reads san-Latn") on every
    # parse, which the live copy no longer bears out. Its explicitly tagged
    # Sanskrit stanzas stay san-Latn.
    #
    # == Machine-read text (declared)
    #
    # The README names the files made from scans with machine OCR: the
    # Chandōmbudhi, the Cāvuṇḍarāyapurāṇaṁ (not proofread), the Karṇāṭaka
    # Kādambari (proofread only in part) → text_nature machine-ocr; Gai's
    # inscriptions (proofread in full by Ollett) → corrected-ocr. Each
    # carries the README's own words as ocr_note.
    #
    # == Dating and places
    #
    # The TEI headers carry only edition years. The repo README dates
    # eleven files' works ("941", "953", "ca. 990", "ca. 995", "ca. 1000",
    # "ca. 1042", "ca. 1230") — those ride as the attributed COMPOSITION
    # class on the :structured lane (keyed by the work's siglum, a "ca."
    # year as a one-year envelope with the "ca." kept in raw). Gai's
    # inscriptions take their file title's "8th, 9th and 10th centuries
    # A.D." as a 701–1000 envelope at document grain, and each inscription
    # carries its own printed date and find-place as typed segs in its head
    # (<seg type="date">A.D. 709.</seg> <seg type="place">At—Aihoḷe,
    # Bijapur Dist. …</seg>): mined onto its passage as a structured
    # "date" (inscription_date — Gai's own A.D. years, his Śaka and regnal
    # conversions included; "About"/"c." a one-year envelope with the hedge
    # in raw; "Not later than" the far bound only; "Middle of 8th cent."
    # raw only) and a verbatim "place" ("At—" dropped, "AT—?" none). Census
    # 2026-12-13 over the live file: 109 inscriptions, 108 dated within
    # 675–996, 1 raw only; 54 placed. The timeline projects them at
    # passage grain (Store::TimelineBuilder::PassageDates, axis source
    # "kannada-texts-inscriptions": 108 rows on the 2026-12-13 sync), beside
    # the document's 701–1000 envelope. The head still rides whole. The
    # other eight works carry no date
    # anywhere in the asset: undated, never guessed. Seven files (Harihara
    # ×2, Honnamma, Kanakadāsa ×2, Rāghavāṅka, Ratnākaravarṇi) carry their
    # sourceDesc only inside an XML
    # comment (Ponna's edition, a template left commented out) — no edition
    # claim is mined from them.
    class KannadaTexts < OllettTextsBase
      SLUG = "kannada-texts"
      REPO_URL = "https://github.com/aso2101/kannada_texts"
      NAME = "Kannada Digital Texts Project — Old and Middle Kannada classics in TEI (A. Ollett)"
      LICENSE = "CC BY-SA 4.0 in the files that state it (\"Kannada Digital Texts Project. Distributed under a " \
                "Creative Commons Attribution-ShareAlike 4.0 license.\" — the in-file grant governs), census " \
                "2026-10-11; the files stating no licence take the README's default, CC BY 4.0 (\"Unless " \
                "specified otherwise, the data provided in this repository is made available under a CC-BY 4.0 " \
                "license.\"), census 2026-12-12; class attribution"
      CREDIT = "Kannada Digital Texts Project — Andrew Ollett (TEI), Krishnaprasada G. and Adishila " \
               "Publications (text entry and correction); github.com/aso2101/kannada_texts"
      DEFAULT_LANGUAGE = "kan-Latn"
      ALLOWED_LANGUAGES = %w[kan-Latn san-Latn].freeze

      README_GRANT = {
        label: "CC BY 4.0", url: "https://creativecommons.org/licenses/by/4.0/",
        statement: "Repository README: \"Unless specified otherwise, the data provided in this repository is made " \
                   "available under a CC-BY 4.0 license.\" (the file specifies no licence of its own)"
      }.freeze

      LANGUAGE_REPAIRS = { "HaDha" => "kan-Latn" }.freeze # Honnamma, Hadibadeya Dharma

      # README "Texts included so far" (retrieved 2026-10-11), keyed by the
      # work's TEI siglum → [not_before, not_after, upstream wording].
      README_DATES = {
        "Ādi" => [941, 941, "941"],
        "ViVi" => [941, 941, "941"],
        "ŚāPu" => [953, 953, "953"],
        "VaPu" => [1042, 1042, "ca. 1042"],
        "Kāvyāva" => [1042, 1042, "ca. 1042"],
        "KaBhāBhū" => [1042, 1042, "ca. 1042"],
        "CāPu" => [990, 990, "ca. 990"],
        "Chandō" => [995, 995, "ca. 995"],
        "SāBhīVi" => [1000, 1000, "ca. 1000"],
        "RaNi" => [1000, 1000, "ca. 1000"],
        "Ananta" => [1230, 1230, "ca. 1230"]
      }.freeze

      # Gai's file title, "Text of the Inscriptions (of 8th, 9th and 10th
      # centuries A.D.)" → the three centuries' bounds.
      TITLE_DATES = { "Gai" => [701, 1000, "8th, 9th and 10th centuries A.D."] }.freeze

      # README "AI-assisted processing and OCR", keyed by siglum →
      # [text_nature, the README's words for the file].
      MACHINE_READ = {
        "Chandō" => ["machine-ocr", "OCR of the page images (not proofread) — repository README"],
        "CāPu" => ["machine-ocr", "OCR of the page images of two scans, from two independent readings per page " \
                                  "that were merged; not proofread — repository README"],
        "KaKā" => ["machine-ocr", "OCR of the page images, from two independent readings that were merged; " \
                                  "proofread only in part — repository README"],
        "Gai" => ["corrected-ocr", "OCR of the page images, from two independent readings per page whose " \
                                   "differences were decided against the page images; the whole text was then " \
                                   "proofread by Andrew Ollett — repository README"]
      }.freeze

      # Gai's year after "A.D." — a bare year, an abbreviated range
      # ("710-20", "893-94"), a parenthesized alternative ("897 (898)") —
      # or the year before it ("About 750 A.D.").
      AD_TAIL = /A\.D\.(?<tail>.*)\z/
      AD_YEARS = /(?<first>\d{3,4})(?:\s*-\s*(?<last>\d{1,4}))?/
      AD_BEFORE = /(?<year>\d{3,4})\s*A\.D\./
      NOT_LATER = /\Anot later than/i
      UNKNOWN_PLACE = /\A[?\s]*\z/
      PLACE_LEAD = /\A\s*at\s*(?:—|--)\s*/i

      # An inscription's printed date as {not_before, not_after, raw}: the
      # A.D. years Gai prints (his own Śaka/regnal conversions), every
      # stated year inside the envelope; "About"/"c." keep their one-year
      # envelope with the hedge in raw (the README-date shape); "Not later
      # than" bounds the far side only; a date naming no A.D. year ("Middle
      # of 8th cent. A.D.") stays raw only.
      def self.inscription_date(raw)
        years = if (tail = AD_TAIL.match(raw)) && tail[:tail].match?(AD_YEARS)
                  tail[:tail].scan(AD_YEARS).flat_map { |first, last| expand_years(first, last) }
                elsif (before = AD_BEFORE.match(raw))
                  [before[:year].to_i]
                else
                  []
                end
        return { "raw" => raw } if years.empty?

        low = NOT_LATER.match?(raw) ? nil : years.min
        { "not_before" => low, "not_after" => years.max, "raw" => raw }.compact
      end

      # "710-20" → [710, 720]: the second year's digits replace the first's tail.
      def self.expand_years(first, last)
        return [first.to_i] unless last

        [first.to_i, (first[0, first.size - last.size] + last).to_i]
      end

      private

      # Gai's inscriptions: the head's typed date and place segs become the
      # passage's structured date and find-place (class note).
      def refine_passage(annotations, head_segs)
        refined = annotations.dup
        refined["date"] = self.class.inscription_date(head_segs["date"]) if head_segs["date"]
        place = head_segs["place"].to_s.sub(PLACE_LEAD, "").delete_suffix(".").strip
        refined["place"] = place unless place.match?(UNKNOWN_PLACE)
        refined
      end

      def refine_metadata(metadata)
        refined = metadata.dup
        if (low, high, wording = README_DATES[metadata["siglum"]])
          refined["date"] = { "not_before" => low, "not_after" => high,
                              "raw" => "#{wording} (the repository README's date for the work)" }
        elsif (low, high, wording = TITLE_DATES[metadata["siglum"]])
          refined["date"] = { "not_before" => low, "not_after" => high, "raw" => "#{wording} (the file's title)" }
        end
        if (nature, note = MACHINE_READ[metadata["siglum"]])
          refined["text_nature"] = nature
          refined["ocr_note"] = note
        end
        if (repaired = LANGUAGE_REPAIRS[metadata["siglum"]])
          refined["language_repair"] = "upstream <text xml:lang> reads san-Latn; the work is Kannada → #{repaired}"
        end
        refined
      end
    end
  end
end
