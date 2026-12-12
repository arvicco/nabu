# frozen_string_literal: true

require_relative "definitions_json_shelf"
require_relative "kalkar_json_parser"

module Nabu
  module Adapters
    # Kalkar: Otto Kalkar, Ordbog til det ældre danske Sprog (1300–1700)
    # (København, 1881–1918, four volumes and a supplement) — the
    # historical dictionary of Danish from the Middle Danish charters and
    # laws to the early modern prints, in Sampo Silvennoinen's machine-
    # readable edition (github.com/stscoundrel/old-danish-dictionary). The
    # first Danish dictionary shelf, and a sibling of the cleasby-vigfusson
    # and zoega shelves (same editor, same base).
    #
    # Provenance: the page images are the facsimile edition published by
    # Historisk institutt, Universitetet i Bergen, with Statsarkivet i
    # Bergen (2000, Frode Ulvund; www.hist.uib.no/kalkar); the text is
    # Silvennoinen's own OCR of those scans (tesseract.js, his
    # old-danish-dictionary-builder: scrape → rotate skewed pages → OCR →
    # split into entries). Raw OCR, uncorrected — taken as it is (the
    # house rule for pre-modern texts); damaged headwords stay verbatim.
    #
    # Stored language da with the per-source override da → da:old (tier
    # approximation, config/lect_overrides.yml): the book's span runs past
    # the da:old band (1100–1525) into early modern Danish (to 1700), and
    # no entry prints its own date — declared coarse.
    #
    # == Upstream / grains (verified 2026-12-13)
    #
    # The repo (main 3f88d64, data last rebuilt 2024-06-02 "Fix empty
    # headwords") is a Node.js package serving ONE dataset:
    # resources/dictionary.json.gz (6,589,011 B gzipped, 17,618,449 B
    # JSON) — ACCEPTED. src/abbreviations.ts — the book's abbreviation key
    # as package code (a TypeScript Map) — REJECTED by rule (not entries;
    # the bodies keep the abbreviations verbatim). The rest is package
    # code and tooling. Not fetched: the norse-dictionaries-sqlite copy
    # (old-danish-dictionary.json, 18,199,146 B, 45,408 records, committed
    # 2024-03-29) — an OLDER build, before the A-page and empty-headword
    # fixes this repo carries.
    #
    # Census through the house parser (full file, 2026-12-13): 45,245
    # records → 45,204 entries + 41 skipped by rule (no definition text);
    # README: "contains over 45 000 entries" (no exact upstream total).
    # 2,115 headwords are printed more than once (5,560 entries numbered
    # word:n). OCR damage in headwords: 884 records (2.0%) carry a
    # non-letter beyond hyphen/parentheses/space (137 a digit); a 200-entry
    # random sample showed 2 (1.0%).
    #
    # == License
    #
    # LICENSE, verbatim: "MIT License / Copyright (c) 2024 Sampo
    # Silvennoinen". Kalkar died in 1926 — the printed text is public
    # domain; the edition's MIT notice travels with copies →
    # license_class "attribution" (the house MIT precedent).
    class Kalkar < DefinitionsJsonShelf
      MANIFEST = Nabu::SourceManifest.new(
        id: "kalkar",
        name: "Kalkar, Ordbog til det ældre danske Sprog (1881–1918) — stscoundrel OCR edition",
        license: "MIT (verbatim LICENSE: \"MIT License / Copyright (c) 2024 Sampo Silvennoinen\"); " \
                 "the 1881–1918 text is public domain; page images from the facsimile edition of " \
                 "Historisk institutt, Universitetet i Bergen / Statsarkivet i Bergen (2000), " \
                 "OCR by Sampo Silvennoinen",
        license_class: "attribution",
        upstream_url: "https://github.com/stscoundrel/old-danish-dictionary",
        parser_family: "definitions-json"
      )

      JSON_PATH = "resources/dictionary.json.gz"
      REJECTED_PATHS = {
        "src/abbreviations.ts" => "the book's abbreviation key as package code, not entries " \
                                  "(the bodies keep the abbreviations verbatim)"
      }.freeze
      DICTIONARY_SLUG = "kalkar"
      LANGUAGE = "da"
      TITLE = "Ordbog til det ældre danske Sprog (Kalkar 1881–1918)"

      private

      def entry_parser
        KalkarJsonParser.new(language: LANGUAGE)
      end
    end
  end
end
