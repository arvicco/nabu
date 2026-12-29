# frozen_string_literal: true

require_relative "itkin_deposit"

module Nabu
  module Adapters
    # Jacob Levy's two dictionaries of post-biblical Hebrew and Aramaic, in
    # Igor Mendel Itkin's digital edition (Zenodo, CC BY 4.0) — two shelves:
    #
    #   levy-talmudim  Neuhebräisches und chaldäisches Wörterbuch über die
    #                  Talmudim und Midraschim (2nd ed., Berlin and Vienna
    #                  1924, 4 vols., with the supplements of H. L. Fleischer
    #                  and L. Goldschmidt): the Hebrew and Aramaic of the
    #                  Mishnah, both Talmuds and the Midrashim, German glosses.
    #   levy-targumim  Chaldäisches Wörterbuch über die Targumim und einen
    #                  großen Theil des rabbinischen Schriftthums (2 vols.):
    #                  the Aramaic of the Targums.
    #
    # The text was transcribed from page images with a language model
    # (upstream: "Transcribed with Claude (Anthropic, 2026) from page images
    # in eScriptorium; a working transcription, not a critical edition";
    # "it has not been proofread completely against the print").
    # Abbreviations and references were marked by script.
    #
    # == Delivery grains (census of the v1.3.0 zip, 2026-12-28)
    #
    # - data/levy-talmud-midrasch.json — TAKEN: 19,503 entries = the
    #   record's "19,503 entries" (23,362 heads = README "Headwords"),
    #   residue 0.
    # - data/levy-targumim.json — TAKEN: 7,232 entries = "7,232 entries"
    #   (8,682 heads), residue 0.
    # - dsl/*.dsl — the same dictionaries as ABBYY Lingvo DSL: REJECTED, a
    #   second rendering of the JSON (counted twice otherwise).
    # - abbreviations/*.json — Levy's printed lists of abbreviations, used
    #   upstream for the HTML's expansions: REJECTED (not entries; the
    #   expansions stay in the canonical HTML).
    # - portraits/ (a portrait of Levy and its README), README.md,
    #   README.de.md, LICENSE.md, CITATION.cff, .zenodo.json — REJECTED
    #   (deposit documentation).
    #
    # == Language per entry
    #
    # levy-talmudim is heb (Rabbinic Hebrew) except where Levy labels an
    # entry "ch." (chaldäisch; "chald.", "b. ch." for biblical Aramaic):
    # 2,836 of the 19,503 entries are arc and carry the label (dry parse of
    # v1.3.0). Levy never says WHICH Aramaic — Babylonian and Palestinian
    # Talmud, Targum alike are "ch." — so no entry claims tmr or jpa (the
    # Jastrow stance; declared coarseness). levy-targumim is arc as a whole:
    # the book's own scope is the Targums' Aramaic.
    #
    # == Citations (dry parse of v1.3.0)
    #
    # levy-talmudim: 53,094 distinct-per-entry refs, 8,176 of them Tanakh
    # verses onto oshb; levy-targumim: 38,390, 170 onto oshb (upstream
    # points Levy's Targum loci at the Targum quoted since 1.3.0 — Onkelos,
    # Jonathan, Pseudo-Jonathan, the Fragment Targum, the Targums of the
    # Writings — kept without a work key, as the Jastrow shelf keeps its
    # Talmud and Targum refs). Crossrefs: 6,404 + 925 "s. …" pointers (the
    # bare see-entries and the pointers inside articles; 5,105 of the
    # Talmud shelf's resolve to a headword of that shelf).
    #
    # == Licence (read first-hand 2026-12-28)
    #
    # Zenodo record 24724900 (v1.3.0, 2026-12-01) licence field
    # "cc-by-4.0"; LICENSE.md verbatim: "Jacob Levy's dictionaries and the
    # supplements by H. L. Fleischer and L. Goldschmidt are in the public
    # domain. The transcription, the structured data (`data/`), the DSL
    # dictionaries (`dsl/`) and the abbreviation lists (`abbreviations/`) in
    # this repository are licensed under the Creative Commons Attribution
    # 4.0 International License (CC BY 4.0)". Class attribution.
    class Levy < ItkinDeposit
      RECORD_URL = "https://zenodo.org/records/24724900"
      ZIP_URL = "https://zenodo.org/api/records/24724900/files/mitkin89/levy-dictionaries-1.3.0.zip/content"
      # sha256 of the 20,419,306-byte v1.3.0 zip, downloaded 2026-12-28
      # (md5 0dbb4711ba4574bb7ff2fd49a75bfd55 = the record's checksum).
      ZIP_SHA256 = "992a72857ef7145da79b2699751bf85f5c2edf9c4c5d4b326632a8b6f31cd9fc"

      MANIFEST = Nabu::SourceManifest.new(
        id: "levy",
        name: "Levy, Wörterbuch über die Talmudim und Midraschim and Chaldäisches Wörterbuch über die " \
              "Targumim — digital edition (Itkin)",
        license: "CC BY 4.0 — LICENSE.md: \"Jacob Levy's dictionaries and the supplements by H. L. Fleischer " \
                 "and L. Goldschmidt are in the public domain. The transcription, the structured data " \
                 "(`data/`), the DSL dictionaries (`dsl/`) and the abbreviation lists (`abbreviations/`) in this " \
                 "repository are licensed under the Creative Commons Attribution 4.0 International License " \
                 "(CC BY 4.0)\"; Zenodo record 24724900 licence field cc-by-4.0",
        license_class: "attribution",
        upstream_url: RECORD_URL,
        parser_family: "safran-json",
        credit: "Igor Mendel Itkin (ed.), Levy's dictionaries – digital edition, version 1.3.0, 2026, " \
                "Zenodo, doi:10.5281/zenodo.24724900 (CC BY 4.0) — a working transcription made with a " \
                "language model, not proofread completely against the print."
      )

      SHELVES = {
        "levy-talmudim" => {
          file: "data/levy-talmud-midrasch.json", language: "heb",
          title: "Levy, Neuhebräisches und chaldäisches Wörterbuch über die Talmudim und Midraschim " \
                 "(1924) — Rabbinic Hebrew and Jewish Aramaic–German",
          options: { chaldaic_labels: true }
        }.freeze,
        "levy-targumim" => {
          file: "data/levy-targumim.json", language: "arc",
          title: "Levy, Chaldäisches Wörterbuch über die Targumim — Targum Aramaic–German"
        }.freeze
      }.freeze

      SKIPPED = [
        ["dsl/*.dsl", "the dictionaries again as ABBYY Lingvo DSL, a second rendering of the JSON"],
        ["abbreviations/*.json", "Levy's lists of abbreviations, not entries"],
        ["portraits/*", "a portrait of Levy and its note"],
        ["*", "deposit documentation (README, licence, citation, Zenodo metadata)"]
      ].freeze
    end
  end
end
