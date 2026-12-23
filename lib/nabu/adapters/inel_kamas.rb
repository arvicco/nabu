# frozen_string_literal: true

require_relative "inel_corpus"

module Nabu
  module Adapters
    # inel-kamas — the INEL Kamas Corpus, version 2.0 (Gusev, Klooster,
    # Wagner-Nagy 2023; Universität Hamburg research data repository,
    # record 13882, DOI 10.25592/uhhfdm.13882, concept 9740;
    # hdl.handle.net/11022/0000-0007-FC25-4). Kamas (xas), the extinct
    # Samoyedic language of the Sayan foothills, in its two connected
    # records: the folklore texts Kai Donner wrote down in 1912–1914
    # (published by Joki in Kai Donners Kamassisches Wörterbuch, 1944;
    # release 2.0 adds Klumpp's phonetic transcription of the manuscripts
    # as the stl tier) and the tape recordings of the last speaker,
    # Klavdiya Plotnikova, made in Abalakovo, Tallinn and Tartu in
    # 1964–1970. Every text is glossed morpheme by morpheme, translated
    # into English, Russian and German, and annotated for syntactic
    # functions, semantic roles, Russian borrowings and code-switching.
    # The reader and the axes are InelCorpus's.
    #
    # == License (read first-hand 2026-12-23)
    #
    # The record: "Open Access", "Creative Commons Attribution Non
    # Commercial Share Alike 4.0 International" (license id
    # CC-BY-NC-SA-4.0 in the record's metadata); the corpus catalogue
    # itself: DC:rights "CC BY-NC-SA 4.0", rights holder the INEL project
    # (Institut für Finnougristik/Uralistik, Universität Hamburg) → class nc.
    #
    # == Reconciliation (the noaudio zip's directory, 2026-12-23)
    #
    # 807 members: 154 .exb (one per text: flk 98, misc 44, nar 11,
    # song 1 by directory) — the record's "154 texts"; kamas.coma lists
    # 155 Communications, the 155th (NN_1914_SU0233, Donner's phonographic
    # recording, "included without a transcript" by the documentation)
    # skipped by rule. Sentences: 13,786 by the documentation (§2.5);
    # the 154 .exb hold 13,769 ref events (none blank), every one a
    # passage — the 17 are the documentation's count against its own
    # files, not a loss here. Two texts carry ref-label typos read past
    # by the parser (AA_1914_Brothers_flk "(004.007))",
    # PKZ_196X_SunMoonAndRaven_flk "(002)np.h:S"). Taken by Range: 155
    # members (154 .exb + the coma), 33.9 MB of the 84.9 MB zip; never
    # read: the 154 .exs, 154 .eaf, 154 _tei.xml, 31 PDFs (30 text scans
    # + the documentation).
    class InelKamas < InelCorpus
      SLUG = "inel-kamas"
      LANGUAGE = "xas"
      CORPUS = "INEL Kamas Corpus"
      VERSION = "2.0"
      COMA = "kamas.coma"
      RECORD_ID = 13_882
      RECORD_URL = "https://www.fdr.uni-hamburg.de/record/13882"
      ZIP_URL = "https://www.fdr.uni-hamburg.de/api/files/01e9d25b-19b8-4b2d-b53b-d372935f8401/kamas-2.0-noaudio.zip"
      # sha256 of the kamas-2.0-noaudio.zip central directory (the
      # ZipRangeFetch identity; 807 members, 84,942,035 bytes, read by
      # Range 2026-12-23).
      DIRECTORY_SHA256 = "1e3e9e86816ae477252e2fea9ae9be82edb376c45a76f42a68cd2a6d1167a872"

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "INEL Kamas Corpus (Universität Hamburg)",
        license: "\"Creative Commons Attribution Non Commercial Share Alike 4.0 International\", " \
                 "\"Open Access\" (the repository record 13882, read 2026-12-23; the corpus catalogue's " \
                 "DC:rights \"CC BY-NC-SA 4.0\", rights holder the INEL project, Institut für " \
                 "Finnougristik/Uralistik, Universität Hamburg). Attribution, non-commercial, share-alike",
        license_class: "nc",
        upstream_url: RECORD_URL,
        parser_family: "exmaralda-exb",
        credit: "Gusev, Valentin; Klooster, Tiina; Wagner-Nagy, Beáta. 2023. INEL Kamas Corpus. Version 2.0. " \
                "http://hdl.handle.net/11022/0000-0007-FC25-4. Archived at Universität Hamburg. In: The INEL " \
                "corpora of indigenous Northern Eurasian languages."
      )

      def self.manifest = MANIFEST
    end
  end
end
