# frozen_string_literal: true

require_relative "inel_corpus"

module Nabu
  module Adapters
    # inel-selkup — the INEL Selkup Corpus, version 2.0 (Brykina, Orlova,
    # Wagner-Nagy 2021; Universität Hamburg research data repository,
    # record 9754, DOI 10.25592/uhhfdm.9754,
    # hdl.handle.net/11022/0000-0007-F4D9-1): Selkup (sel) from Angelina
    # Kuzmina's archive of the 1960s and 1970s — folklore, narratives,
    # translations from Russian, songs and conversations in the Northern
    # (Taz, Tolka, Baikha), Central (Tym, Narym) and Southern (Ket, Middle
    # Ob, Chaya) dialect groups, transcribed, glossed morpheme by morpheme
    # and translated into English, Russian and German by hand. The reader
    # and the axes are InelCorpus's; the coma's Dialect group is the lect
    # claim, read by the inel-selkup-dialect-group rule onto the registry's
    # sel/nor, sel/cen and sel/sou.
    #
    # == License (read first-hand 2026-12-23)
    #
    # The record: "Open Access", "Creative Commons Attribution Non
    # Commercial Share Alike 4.0 International"; the corpus catalogue's
    # DC:rights "CC BY-NC-SA 4.0" → class nc.
    #
    # == Reconciliation (the noaudio zip's directory, 2026-12-23)
    #
    # 1,889 members: 352 .exb = the documentation's "352 transcripts with
    # glossing (102 folklore, 205 narrative, 27 translations, 13 songs, 5
    # conversations)", 14,509 sentences, 81,498 words (§2.5; Northern 76,
    # Central 34, Southern 242). The coma lists 395 Communications, 43 of
    # them non-glossed texts and recordings without an .exb — skipped by
    # rule. There is no lite package: the noaudio zip is 2.1 GB, almost all
    # of it the 352 PDF scans of the archive's notebooks. Taken by Range:
    # 353 members (352 .exb + the coma), 63.2 MB; never read: the 352
    # PDFs, 352 .exs, 352 _tei.xml, 73 .eaf and 6 FLEx .flextext exports.
    class InelSelkup < InelCorpus
      SLUG = "inel-selkup"
      LANGUAGE = "sel"
      CORPUS = "INEL Selkup Corpus"
      VERSION = "2.0"
      COMA = "selkup.coma"
      RECORD_ID = 9754
      RECORD_URL = "https://www.fdr.uni-hamburg.de/record/9754"
      ZIP_URL = "https://www.fdr.uni-hamburg.de/api/files/c55a7c68-a103-4691-bff0-984d36bd015c/selkup-2.0-noaudio.zip"
      # sha256 of the selkup-2.0-noaudio.zip central directory (1,889
      # members, 2,136,536,614 bytes, read by Range 2026-12-23).
      DIRECTORY_SHA256 = "5e0a4af350d52b6d507dadc4c33a3624bc95769f1dbc7e0c3b25dc4936a673e7"

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "INEL Selkup Corpus (Universität Hamburg)",
        license: "\"Creative Commons Attribution Non Commercial Share Alike 4.0 International\", " \
                 "\"Open Access\" (the repository record 9754, read 2026-12-23; the corpus catalogue's " \
                 "DC:rights \"CC BY-NC-SA 4.0\"). Attribution, non-commercial, share-alike",
        license_class: "nc",
        upstream_url: RECORD_URL,
        parser_family: "exmaralda-exb",
        credit: "Brykina, Maria; Orlova, Svetlana; Wagner-Nagy, Beáta. 2021. INEL Selkup Corpus. Version 2.0. " \
                "https://hdl.handle.net/11022/0000-0007-F4D9-1. Archived at Universität Hamburg. In: The INEL " \
                "corpora of indigenous Northern Eurasian languages."
      )

      def self.manifest = MANIFEST
    end
  end
end
