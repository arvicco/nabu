# frozen_string_literal: true

require_relative "sefaria_lexicon"

module Nabu
  module Adapters
    # Marcus Jastrow, *A Dictionary of the Targumim, the Talmud Babli and
    # Yerushalmi, and the Midrashic Literature* (London, Luzac, 1903) as
    # Sefaria serves it (lexicon "Jastrow Dictionary", index "Jastrow"):
    # the vocabulary of the Targums, both Talmuds and the Midrashim,
    # Hebrew and Aramaic, with its references into those texts.
    #
    # == Language, per entry
    #
    # Jastrow marks an entry's language in front of the definition — "ch."
    # (Chaldaic: the Aramaic of the Targums and Talmuds), "h." (Hebrew),
    # "b. h." (a Biblical Hebrew word in its later use), "ch. = h." (an
    # Aramaic word, same as the Hebrew), "Ar." … — on 5,837 of the 32,512
    # entries; the rest carry no label and stand in the Hebrew of the
    # Mishnah and Midrash the book is named for. The shelf is heb (the
    # majority, 29,400 entries); an entry whose label opens with "ch."
    # (3,112) is arc and records that as its "language" annotation, so
    # `define --lang arc` reaches it; every label rides "labels" verbatim.
    # Jastrow never says WHICH Aramaic — Babylonian, Palestinian or
    # Targumic are one "ch." to him — so no entry claims tmr or jpa: arc
    # is the true grain (declared coarseness). arc entries keep their text
    # byte-verbatim (the hbo/arc law: 18 bodies carry pointing NFC would
    # reorder); heb entries are NFC.
    #
    # == Links
    #
    # 94,982 citation rows, 6,635 of them Tanakh verses cited onto the held
    # oshb text; the Talmud, Mishnah, Tosefta, Targum and Midrash refs
    # (Sefaria refs, e.g. "Berakhot 10a:31") are kept as rows without a
    # work key — those texts are held per version on the sefaria shelves.
    # 66,255 crossrefs (Jastrow → Jastrow; 21 of them read whole from the
    # refs list in place of a link the gershayim cut short). The gloss is Jastrow's first
    # italic run (his English meanings are italic).
    #
    # == Counts (dry parse of the 2026-12-12 dump)
    #
    # 32,512 entries (Sefaria's lexicon collection holds 32,512 — no
    # residue; rid unique), 0 errored. The figure is Sefaria's digitized
    # entry set, not the print's headword count.
    #
    # == Licence (Sefaria version record, read 2026-12-13)
    #
    # /api/texts/versions/Jastrow: versionTitle "London, Luzac, 1903",
    # license "Public Domain", digitizedBySefaria true → class open; credit
    # Sefaria.
    class Jastrow < SefariaLexicon
      MANIFEST = Nabu::SourceManifest.new(
        id: "jastrow",
        name: "Jastrow, A Dictionary of the Targumim, the Talmud Babli and Yerushalmi, " \
              "and the Midrashic Literature (1903) — Sefaria",
        license: "Public Domain (Sefaria version record: \"London, Luzac, 1903\", license \"Public Domain\", " \
                 "digitized by Sefaria; credit Sefaria, sefaria.org)",
        license_class: "open",
        upstream_url: SefariaLexiconFetch::DUMP_URL,
        parser_family: "sefaria-lexicon"
      )

      LEXICON = "Jastrow Dictionary"
      DICTIONARY_SLUG = "jastrow"
      TITLE = "A Dictionary of the Targumim, the Talmud Babli and Yerushalmi, and the Midrashic Literature " \
              "(Jastrow, 1903) — Rabbinic Hebrew and Jewish Aramaic–English"
      LANGUAGE = "heb"
      # listed_refs: 21 entries name a gershayim headword (בי"ת) whose link
      # attribute the inner quote cuts short; the refs list holds it whole.
      PARSER_OPTIONS = { italic_gloss: true, listed_refs: true }.freeze

      # Jastrow's "ch." label (first) marks an Aramaic entry.
      ARAMAIC_LABEL = /\A[\s(]*ch\./

      def entry_language(document)
        label = document["language_code"]
        label.is_a?(String) && label.match?(ARAMAIC_LABEL) ? "arc" : nil
      end
    end
  end
end
