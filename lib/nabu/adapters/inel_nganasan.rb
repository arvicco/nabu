# frozen_string_literal: true

require_relative "inel_corpus"

module Nabu
  module Adapters
    # inel-nganasan — the INEL Nganasan Corpus, version 1.0 (Brykina,
    # Gusev, Szeverényi, Wagner-Nagy 2025; Universität Hamburg research
    # data repository, record 17419, hdl.handle.net/11022/0000-0007-FE63-C):
    # Nganasan (nio) of the Taimyr peninsula recorded 1933–2019 — the epic
    # sitaby with their sung fragments, the dyurymy tales, other folklore,
    # narratives, conversations, songs — built on the Nganasan Spoken
    # Language Corpus; the glossed part transcribed, glossed morpheme by
    # morpheme and translated into English and Russian by hand. The reader
    # and the axes are InelCorpus's (the coma names the year "Year of
    # recording" here).
    #
    # == License (read first-hand 2026-12-23)
    #
    # The record: "Open Access", "Creative Commons Attribution Non
    # Commercial Share Alike 4.0 International"; the corpus catalogue's
    # DC:license https://creativecommons.org/licenses/by-nc-sa/4.0/legalcode
    # → class nc.
    #
    # == Reconciliation (the lite zip's directory, 2026-12-23)
    #
    # 950 members: 236 .exb (flkd 100, nar 78, flks 23, conv 14, flk 11,
    # song 9, transl 1 by directory) = the documentation's Table 2 (the
    # glossed part: 236 texts, 34,872 sentences, 221,747 tokens). The coma
    # lists 476 Communications: the 236 with a transcript and the archival
    # part, "210 texts" of audio and "30 manuscripts" (documentation §2.4)
    # with no .exb — 240 skipped by rule. Taken by Range: 237 members
    # (236 .exb + the coma), 142.1 MB unpacked of the 119.5 MB zip; never
    # read: 236 .exs, 236 .eaf, 236 _tei.xml, the two corpus-utilities
    # panels, coma_overview.html and the documentation PDF.
    class InelNganasan < InelCorpus
      SLUG = "inel-nganasan"
      LANGUAGE = "nio"
      CORPUS = "INEL Nganasan Corpus"
      VERSION = "1.0"
      COMA = "nganasan.coma"
      RECORD_ID = 17_419
      RECORD_URL = "https://www.fdr.uni-hamburg.de/record/17419"
      ZIP_URL = "https://www.fdr.uni-hamburg.de/api/files/86fcdc86-4b70-4226-8401-1c9e0a570b1d/nganasan-1.0-lite.zip"
      # sha256 of the nganasan-1.0-lite.zip central directory (950 members,
      # 119,477,875 bytes, read by Range 2026-12-23).
      DIRECTORY_SHA256 = "045e567643adc84412b5a62369a4842cc5aaf1cd83c3f2349c0bb792e701a5a2"

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "INEL Nganasan Corpus (Universität Hamburg)",
        license: "\"Creative Commons Attribution Non Commercial Share Alike 4.0 International\", " \
                 "\"Open Access\" (the repository record 17419, read 2026-12-23; the corpus catalogue's " \
                 "DC:license https://creativecommons.org/licenses/by-nc-sa/4.0/legalcode). Attribution, " \
                 "non-commercial, share-alike",
        license_class: "nc",
        upstream_url: RECORD_URL,
        parser_family: "exmaralda-exb",
        credit: "Brykina, Maria; Gusev, Valentin; Szeverényi, Sándor; Wagner-Nagy, Beáta. INEL Nganasan Corpus. " \
                "Version 1.0. 2025. https://hdl.handle.net/11022/0000-0007-FE63-C. Archived at Universität " \
                "Hamburg. In: The INEL corpora of indigenous Northern Eurasian languages."
      )

      def self.manifest = MANIFEST
    end
  end
end
