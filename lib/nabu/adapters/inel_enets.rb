# frozen_string_literal: true

require_relative "inel_corpus"

module Nabu
  module Adapters
    # inel-enets — the INEL Enets Corpus, version 1.1 (Shluinsky, Khanina,
    # Wagner-Nagy 2025; Universität Hamburg research data repository,
    # record 18195, hdl.handle.net/11022/0000-0008-005C-1; version 1.0 is
    # record 16182): Forest Enets (enf) and Tundra Enets (enh) recorded
    # 1962–2017 on the lower Yenisei — narratives, folklore, conversations
    # and songs, transcribed, glossed morpheme by morpheme and translated
    # by hand. The reader and the axes are InelCorpus's; the coma codes
    # each text enf or enh, and the ten conversations between a Forest and
    # a Tundra speaker "enh; enf" — upstream classes those as Tundra
    # ("Texts where a FE speaker interacts with TE speakers are classified
    # here as TE texts", documentation §2.4), so the document is enh and
    # each sentence takes its speaker's L1.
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
    # 2,718 members: 678 .exb (nar 430, flk 151, conv 71, song 25, transl
    # 1 by directory) = the documentation's Table 1 (678 texts: Forest 541,
    # Tundra 137; 54,133 sentences, 218,711 tokens); the coma lists 678
    # Communications, every one with a transcript. Taken by Range: 679
    # members (678 .exb + the coma), 145.3 MB unpacked of the 110.5 MB zip;
    # never read: 678 .exs, 678 .eaf, 678 _tei.xml, the two
    # corpus-utilities panels, coma_overview.html, the documentation PDF.
    class InelEnets < InelCorpus
      SLUG = "inel-enets"
      LANGUAGE = "enf"
      DIALECT_LANGUAGES = { "Forest" => "enf", "Tundra" => "enh" }.freeze
      CORPUS = "INEL Enets Corpus"
      VERSION = "1.1"
      COMA = "enets.coma"
      RECORD_ID = 18_195
      RECORD_URL = "https://www.fdr.uni-hamburg.de/record/18195"
      ZIP_URL = "https://www.fdr.uni-hamburg.de/api/files/e64c34fd-6f53-4559-bd33-3d20d08bb3f8/enets-1.1-lite.zip"
      # sha256 of the enets-1.1-lite.zip central directory (2,718 members,
      # 110,506,005 bytes, read by Range 2026-12-23).
      DIRECTORY_SHA256 = "21475035e727cc3160aa32d45392bc5ffa7b6333ccdd89bf30c293a1a6ba4d7f"

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "INEL Enets Corpus (Universität Hamburg)",
        license: "\"Creative Commons Attribution Non Commercial Share Alike 4.0 International\", " \
                 "\"Open Access\" (the repository record 18195, read 2026-12-23; the corpus catalogue's " \
                 "DC:license https://creativecommons.org/licenses/by-nc-sa/4.0/legalcode, rights holder the " \
                 "INEL project, Institut für Finnougristik/Uralistik, Universität Hamburg). Attribution, " \
                 "non-commercial, share-alike",
        license_class: "nc",
        upstream_url: RECORD_URL,
        parser_family: "exmaralda-exb",
        credit: "Shluinsky, Andrey; Khanina, Olesya; Wagner-Nagy, Beáta. 2025. INEL Enets Corpus. Version 1.1. " \
                "https://hdl.handle.net/11022/0000-0008-005C-1. Archived at Universität Hamburg. In: The INEL " \
                "corpora of indigenous Northern Eurasian languages."
      )

      def self.manifest = MANIFEST
    end
  end
end
