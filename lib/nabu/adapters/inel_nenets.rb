# frozen_string_literal: true

require_relative "inel_corpus"

module Nabu
  module Adapters
    # inel-nenets — the INEL Nenets Corpus, version 1.0 (Budzisch,
    # Wagner-Nagy 2024; Universität Hamburg research data repository,
    # record 16518, hdl.handle.net/11022/0000-0007-FE37-E): Forest
    # and Tundra Nenets (yrk) texts recorded 1940–2011 — folklore,
    # narratives, a song and an elicitation — most from published
    # collections (with their original Cyrillic or phonetic transcription
    # beside as st/stl and the published Russian as ltr), some from tapes;
    # every sentence glossed morpheme by morpheme and translated into
    # English, Russian and German (some into Hungarian). The reader and
    # the axes are InelCorpus's; the coma's Variety (Forest / Tundra) is
    # the lect claim, read by the inel-nenets-variety rule onto the
    # registry's yrk/for and yrk/tun.
    #
    # == License (read first-hand 2026-12-23)
    #
    # The record: "Open Access", "Creative Commons Attribution Non
    # Commercial Share Alike 4.0 International"; the corpus catalogue's
    # DC:license https://creativecommons.org/licenses/by-nc-sa/4.0/legalcode,
    # rights holder the INEL project → class nc.
    #
    # == Reconciliation (the lite zip's directory, 2026-12-23)
    #
    # 549 members: 136 .exb (flk 94, nar 40, sng 1, el 1 by directory;
    # by the coma's Genre flk 95, nar 39, sng 1, el 1 — one folklore text
    # sits in nar/) = the documentation's Table 2 (136 texts: Forest 80,
    # Tundra 56; 10,254 sentences, 61,278 tokens); the coma lists 136
    # Communications, every one with a transcript. All 136 load, 10,254
    # sentences: two texts carry two sentences' labels merged into one
    # ref event, cited by the first (YaEA_1976_OldWomanMarincha_flk
    # 051/052, YaVD_1976_OldKhantysSon_flk 069/070). Taken by Range: 137
    # members (136 .exb + the coma), 39.7 MB unpacked of the 34.6 MB zip;
    # never read: 136 .exs, 136 .eaf, 136 _tei.xml, the two
    # corpus-utilities annotation panels, coma_overview.html and the
    # documentation PDF.
    class InelNenets < InelCorpus
      SLUG = "inel-nenets"
      LANGUAGE = "yrk"
      CORPUS = "INEL Nenets Corpus"
      VERSION = "1.0"
      COMA = "nenets.coma"
      RECORD_ID = 16_518
      RECORD_URL = "https://www.fdr.uni-hamburg.de/record/16518"
      ZIP_URL = "https://www.fdr.uni-hamburg.de/api/files/3d548b9a-8890-463d-b040-87cff2671021/nenets-1.0-lite.zip"
      # sha256 of the nenets-1.0-lite.zip central directory (549 members,
      # 34,648,270 bytes, read by Range 2026-12-23).
      DIRECTORY_SHA256 = "46d1b00da64efa143b207b3f38fb79e1d946bd67977de6b51e56ceb04bfc78e6"

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "INEL Nenets Corpus (Universität Hamburg)",
        license: "\"Creative Commons Attribution Non Commercial Share Alike 4.0 International\", " \
                 "\"Open Access\" (the repository record 16518, read 2026-12-23; the corpus catalogue's " \
                 "DC:license https://creativecommons.org/licenses/by-nc-sa/4.0/legalcode, rights holder the " \
                 "INEL project, Institut für Finnougristik/Uralistik, Universität Hamburg). Attribution, " \
                 "non-commercial, share-alike",
        license_class: "nc",
        upstream_url: RECORD_URL,
        parser_family: "exmaralda-exb",
        credit: "Budzisch, Josefina; Wagner-Nagy, Beáta. 2024. INEL Nenets Corpus. Version 1.0. " \
                "https://hdl.handle.net/11022/0000-0007-FE37-E. Archived at Universität Hamburg. In: The INEL " \
                "corpora of indigenous Northern Eurasian languages."
      )

      def self.manifest = MANIFEST
    end
  end
end
