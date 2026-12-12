# frozen_string_literal: true

require_relative "definitions_json_shelf"
require_relative "fritzner_txt_parser"

module Nabu
  module Adapters
    # Fritzner: Johan Fritzner, Ordbog over det gamle norske Sprog
    # (Kristiania, 1867; second edition 1883–1896, three volumes) — the
    # largest dictionary of Old Norse, glossed in Dano-Norwegian, in Sampo
    # Silvennoinen's machine-readable edition (his
    # old-norwegian-dictionary-builder, the origin of the
    # old-norwegian-dictionary package). Beside the cleasby-vigfusson and
    # zoega shelves, deliberately unmerged (three witnesses, one fold).
    #
    # Stored language non, the cleasby-vigfusson stance: upstream's own
    # README says the book "is practically a dictionary of western Old
    # Norse" despite its "Old Norwegian" title; no entry prints a stage,
    # so the shelf claims the registry's undivided anchor (declared
    # coarse — no:old and isl:old are both inside its scope).
    #
    # == Upstream / grains (verified 2026-12-13)
    #
    # The repo (main 86daa1f; the data file unchanged since 2022-01-12) is
    # a Go program around ONE dataset: reader/resources/dictionary.txt
    # (14,456,590 B, 42,022 lines of "headword|word class|definition") —
    # ACCEPTED. build/ holds only a .gitkeep (the JSON/DSL/XML/TS outputs
    # are generated, never committed); the rest is Go code. No rejected
    # data grain. Not fetched, all generated from this file: the
    # old-norwegian-dictionary package (src/index.ts, the data hardcoded
    # as a TypeScript module) and norse-dictionaries-sqlite's
    # old-norwegian-dictionary.json (17,279,071 B, 42,021 records,
    # 2024-03-25).
    #
    # Census through the house parser (full file, 2026-12-13): 42,022
    # lines → 42,021 entries + 1 line skipped by rule (the page header
    # "Side"); the builder's own count constant is 42,021 valid entries;
    # README: "over 40 000 word definitions". 2,202 entries are numbered
    # word:n (headwords printed more than once); 386 lines carry the
    # builder's "uten ordklasse" placeholder (no pos annotation). Headword
    # damage: a 200-entry random sample showed none; whole file, 29
    # headwords carry a non-letter — 19 the book's own "?" of an uncertain
    # word, 10 the builder's headword split taking punctuation along
    # ("járnstöng;", "= þat", "allskyndis = allskonar"); kept verbatim.
    #
    # Transcription provenance is not stated upstream (the text shows
    # print line-joins — "denneBetydning" — and flattened superscript
    # citation numbers, consistent with an OCR'd or text-layer source;
    # who scanned or OCRed it is not named).
    #
    # == License
    #
    # LICENSE, verbatim: "MIT License / Copyright (c) 2022 Sampo
    # Silvennoinen". Fritzner died in 1893 — the text is public domain;
    # the edition's MIT notice travels with copies → license_class
    # "attribution" (the house MIT precedent).
    class Fritzner < DefinitionsJsonShelf
      MANIFEST = Nabu::SourceManifest.new(
        id: "fritzner",
        name: "Fritzner, Ordbog over det gamle norske Sprog — stscoundrel edition",
        license: "MIT (verbatim LICENSE: \"MIT License / Copyright (c) 2022 Sampo Silvennoinen\"); " \
                 "Fritzner's text (1867; 2nd ed. 1883–1896) is public domain; transcription " \
                 "provenance not stated upstream",
        license_class: "attribution",
        upstream_url: "https://github.com/stscoundrel/old-norwegian-dictionary-builder",
        parser_family: "definitions-json"
      )

      JSON_PATH = "reader/resources/dictionary.txt"
      REJECTED_PATHS = {}.freeze
      DICTIONARY_SLUG = "fritzner"
      LANGUAGE = "non"
      TITLE = "Ordbog over det gamle norske Sprog (Fritzner)"

      private

      def entry_parser
        FritznerTxtParser.new(language: LANGUAGE)
      end
    end
  end
end
