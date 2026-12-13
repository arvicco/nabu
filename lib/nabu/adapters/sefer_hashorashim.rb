# frozen_string_literal: true

require_relative "sefaria_lexicon"

module Nabu
  module Adapters
    # David Kimhi (Radak, Narbonne, c. 1160–1235), *Sefer HaShorashim* — the
    # root dictionary of Biblical Hebrew that closes his Mikhlol, in the
    # Berlin 1847 edition (Biesenthal & Lebrecht) as Sefaria serves it
    # (lexicon "Sefer HaShorashim"). One entry per root; the article is
    # Radak's own medieval Hebrew prose quoting the verses the root occurs
    # in, with the occasional Targum or Talmud parallel.
    #
    # Language: the shelf is hbo — the headwords are the roots of Biblical
    # Hebrew (the object language); the explanatory prose is Radak's
    # medieval Hebrew, the dictionary's meta-language (the title says so).
    # hbo is NFC-exempt, so the pointed quotations stay byte-verbatim:
    # 2,052 of the 2,101 bodies carry pointing NFC would reorder.
    #
    # == Counts (dry parse of the 2026-12-12 dump)
    #
    # 2,101 entries (Sefaria's lexicon collection holds 2,101 "Sefer
    # HaShorashim" documents — no residue; rid unique), 0 errored; 23,146
    # citation rows, 22,590 of them Tanakh verses cited onto the held oshb
    # text. REJECTED: the 501 "Animadversions by Elias Levita on Sefer
    # HaShorashim" documents — Levita's 16th-century glosses, a separate
    # lexicon under the same index, taken by its own shelf
    # (levita-animadversions, whose entries point back here); and the
    # index's text nodes (Introduction, the Biblical Aramaic part keyed by
    # book, Conclusion), which are not lexicon entries.
    #
    # == Licence (Sefaria version record, read 2026-12-13)
    #
    # /api/texts/versions/Sefer_HaShorashim: versionTitle "Sefer
    # HaShorashim, Berlin 1847", license "Public Domain" → class open;
    # credit Sefaria.
    class SeferHashorashim < SefariaLexicon
      MANIFEST = Nabu::SourceManifest.new(
        id: "sefer-hashorashim",
        name: "Radak (David Kimhi), Sefer HaShorashim (Berlin, 1847) — Sefaria",
        license: "Public Domain (Sefaria version record: \"Sefer HaShorashim, Berlin 1847\", license " \
                 "\"Public Domain\"; digitized text served by Sefaria, sefaria.org)",
        license_class: "open",
        upstream_url: SefariaLexiconFetch::DUMP_URL,
        parser_family: "sefaria-lexicon"
      )

      LEXICON = "Sefer HaShorashim"
      DICTIONARY_SLUG = "sefer-hashorashim"
      TITLE = "Sefer HaShorashim (David Kimhi; Berlin, 1847) — Biblical Hebrew roots explained in Hebrew"
      LANGUAGE = "hbo"
    end
  end
end
