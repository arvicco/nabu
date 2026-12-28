# frozen_string_literal: true

require_relative "itkin_deposit"

module Nabu
  module Adapters
    # Samuel Krauss, Griechische und lateinische Lehnwörter im Talmud,
    # Midrasch und Targum, part II (Berlin 1899, with notes by Immanuel
    # Löw) — the dictionary of the Greek and Latin loanwords of rabbinic
    # Hebrew and Jewish Aramaic, in Igor Mendel Itkin's digital edition
    # (Zenodo, CC BY 4.0): one shelf, krauss-lehnwoerter. The same maker,
    # the same safran-json shape as Levy's dictionaries (Adapters::Levy).
    #
    # Each entry gives the loanword in Hebrew letters, Krauss's
    # transliteration, the Greek or Latin donor word and the German
    # meaning, then the loci. The Greek of the lead rides the "etymon"
    # annotation (1,977 of 6,329 entries, dry parse of v1.3.0); Latin donor
    # words stay in the body (they cannot be told from the German by
    # script).
    #
    # The text was transcribed from page images with a language model
    # (upstream: "Transcribed with Claude (Anthropic, 2026) from page images
    # in eScriptorium; a working transcription, not a critical edition").
    #
    # == Delivery grains (census of the v1.3.0 zip, 2026-12-28)
    #
    # - lehnwoerter/krauss-lehnwoerter-2.json — TAKEN: 6,329 entries = the
    #   record's "6,329 entries" (7,336 heads), residue 0.
    # - lehnwoerter/krauss-lehnwoerter-2.dsl — the same as DSL: REJECTED.
    # - lehnwoerter/abbreviations.json — Löw's list of sources and
    #   abbreviations: REJECTED (not entries).
    # - talmudische-archaeologie/ — Krauss's Talmudische Archäologie
    #   (1910–12): the handbook's full text as JSON and Markdown, the index
    #   of vol. III (register.json, 11,727 entries in the dictionary shape,
    #   and register.dsl), the bibliography and 75 figures: REJECTED —
    #   modern scholarly prose and its subject index, not a lexicon of the
    #   ancient vocabulary (the desk scout's verdict, not proposed).
    # - portraits/, README.md, README.de.md, LICENSE.md, CITATION.cff,
    #   .zenodo.json — REJECTED (deposit documentation).
    #
    # == Language
    #
    # The shelf is heb: the loanwords are words of the Mishnah, Talmud,
    # Midrash and Targum in Hebrew letters, which Krauss does not label
    # Hebrew or Aramaic one by one (declared coarseness).
    #
    # == Citations (dry parse of v1.3.0)
    #
    # 11,697 refs, 1,824 of them Tanakh verses onto oshb; the rest (Mishnah,
    # Tosefta, Bavli, Yerushalmi by Guggenheimer's numbering, Midrash
    # Rabbah, Yalkut) kept without a work key. 4,058 crossrefs (Krauss's own
    # pointers to another headword).
    #
    # == Licence (read first-hand 2026-12-28)
    #
    # Zenodo record 24724901 (v1.3.0, 2026-12-01) licence field
    # "cc-by-4.0"; LICENSE.md verbatim: "Samuel Krauss's works and Immanuel
    # Löw's notes are in the public domain. The transcriptions, structured
    # data, DSL dictionaries, figures as extracted and lists in this
    # repository are licensed under the Creative Commons Attribution 4.0
    # International License (CC BY 4.0)". Class attribution.
    class KraussLehnwoerter < ItkinDeposit
      RECORD_URL = "https://zenodo.org/records/24724901"
      ZIP_URL = "https://zenodo.org/api/records/24724901/files/mitkin89/krauss-works-1.3.0.zip/content"
      # sha256 of the 17,155,677-byte v1.3.0 zip, downloaded 2026-12-28
      # (md5 ac6ab44479053b25d0b8441cfe2eb0b7 = the record's checksum).
      ZIP_SHA256 = "b306e8b9cdcdb94849af3577a6bd307498561ab864a3cef7fd632f8b257bd9c2"

      MANIFEST = Nabu::SourceManifest.new(
        id: "krauss-lehnwoerter",
        name: "Krauss, Griechische und lateinische Lehnwörter im Talmud, Midrasch und Targum (1899) — " \
              "digital edition (Itkin)",
        license: "CC BY 4.0 — LICENSE.md: \"Samuel Krauss's works and Immanuel Löw's notes are in the public " \
                 "domain. The transcriptions, structured data, DSL dictionaries, figures as extracted and lists " \
                 "in this repository are licensed under the Creative Commons Attribution 4.0 International " \
                 "License (CC BY 4.0)\"; Zenodo record 24724901 licence field cc-by-4.0",
        license_class: "attribution",
        upstream_url: RECORD_URL,
        parser_family: "safran-json",
        credit: "Igor Mendel Itkin (ed.), Samuel Krauss – digital edition, version 1.3.0, 2026, Zenodo, " \
                "doi:10.5281/zenodo.24724901 (CC BY 4.0) — a working transcription made with a language " \
                "model, not proofread completely against the print."
      )

      SHELVES = {
        "krauss-lehnwoerter" => {
          file: "lehnwoerter/krauss-lehnwoerter-2.json", language: "heb",
          title: "Krauss, Griechische und lateinische Lehnwörter im Talmud, Midrasch und Targum II (1899) — " \
                 "Greek and Latin loanwords of rabbinic Hebrew and Aramaic, German",
          options: { etymon: true }
        }.freeze
      }.freeze

      SKIPPED = [
        ["lehnwoerter/*.dsl", "the dictionary again as ABBYY Lingvo DSL, a second rendering of the JSON"],
        ["lehnwoerter/abbreviations.json", "Löw's list of sources and abbreviations, not entries"],
        ["talmudische-archaeologie/**/*", "Krauss's Talmudische Archäologie (1910–12) — the handbook's text, " \
                                          "its subject index, bibliography and figures; modern scholarly prose, " \
                                          "not a lexicon"],
        ["portraits/*", "a portrait of Krauss and its note"],
        ["*", "deposit documentation (README, licence, citation, Zenodo metadata)"]
      ].freeze
    end
  end
end
